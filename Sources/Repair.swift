import Foundation
import Darwin
import Security

struct InvalidDeveloperSignature: LocalizedError {
    let item: String
    var errorDescription: String? { "The developer signature on \(item) failed verification." }
}

struct RepairReport {
    let output: URL
    let archive: URL
    let inPlace: Bool
    let quarantined: Bool
    var changes: [String]
    var warnings: [String]
    var diagnostics: LaunchNotes?
}

struct Tool {
    let status: Int32
    let message: String

    init(_ path: String, _ arguments: [String]) throws {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        status = process.terminationStatus
        message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum DownloadMarker {
    static func present(on file: URL) throws -> Bool {
        if getxattr(file.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0 { return true }
        if errno == ENOATTR || errno == ENOTSUP { return false }
        throw Problem("Can’t read the download metadata on \(file.lastPathComponent).")
    }

    static func approved(_ file: URL) throws -> Bool {
        let assessment = try Tool("/usr/sbin/spctl", [
            "--assess", "--type", "execute", "--ignore-cache", "--no-cache", "--raw", file.path
        ])
        guard assessment.status == 0,
              let result = try? PropertyListSerialization.propertyList(
                  from: Data(assessment.message.utf8), format: nil
              ) as? [String: Any],
              result["assessment:verdict"] as? Bool == true,
              let authority = result["assessment:authority"] as? [String: Any],
              authority["assessment:authority:override"] == nil,
              result["assessment:override"] == nil else { return false }
        return true
    }
}

struct Repair {
    let target: Target
    let level: Level
    let resetState: Bool
    let resetPrivacy: Bool
    var confirmedQuarantineRemoval = false
    var confirmedLocalSigning = false
    var library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
    private let fm = FileManager.default

    var store: URL { library.appendingPathComponent("Application Support/App Unfucker/Repairs") }
    var archiveOriginal: Bool {
        let parent = target.url.deletingLastPathComponent()
        return target.original.st_uid == getuid() && fm.isWritableFile(atPath: parent.path)
            && target.original.st_dev == (try? attributes(library).st_dev)
    }

    func run() throws -> RepairReport {
        try target.recheck()
        if level == .check {
            guard !resetState && !resetPrivacy && !confirmedQuarantineRemoval && !confirmedLocalSigning else { throw Problem("Choose Repair or Ultra to apply changes.") }
            return RepairReport(output: target.url, archive: store, inPlace: false, quarantined: false,
                                changes: [], warnings: [], diagnostics: .inspect(target, library: library))
        }
        guard target.correctName || level != .repair else {
            throw Problem("Info.plist points at the wrong executable. Ultra can set it to \(target.binary.lastPathComponent).")
        }
        guard !(resetState || resetPrivacy) || (target.resetID != nil && level.signs) else {
            throw Problem("There’s no safe bundle ID for a reset.")
        }
        let downloaded = try DownloadMarker.present(on: target.url)
        guard !confirmedLocalSigning || (level.signs && !resetState && !resetPrivacy) else {
            throw Problem("Local signing needs a signing mode and can’t include resets.")
        }
        let removing = confirmedQuarantineRemoval
        guard !removing || (level.signs && downloaded && !confirmedLocalSigning) else {
            throw Problem("Review the file and confirm quarantine removal for this repair.")
        }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let name = target.url.lastPathComponent.prefix(40) + " repair"
        let folder = store.appendingPathComponent("\(stamp) \(name) \(UUID().uuidString.prefix(8))")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let staged = folder.appendingPathComponent(target.url.lastPathComponent)
        var committed = false
        defer { if !committed { try? fm.removeItem(at: folder) } }

        try fm.copyItem(at: target.url, to: staged)
        let work = try Target(staged)
        guard work.id == target.id, work.binary.lastPathComponent == target.binary.lastPathComponent else {
            throw Problem("The source changed during the copy.")
        }
        var log = [String](), warnings = [String]()
        guard try DownloadMarker.present(on: staged) == downloaded else {
            throw Problem("The copy’s download metadata changed. Original left alone.")
        }
        let deep = level == .ultra
        if deep && work.bundle {
            for framework in try FrameworkLinks.inspect(staged, repair: true) {
                log.append("Rebuilt missing links in \(framework).")
            }
        }
        let files = try inventory(staged)

        if deep && work.bundle {
            try BundleRepairs.repairEntry(staged, log: &log, warnings: &warnings)
        }
        if level.signs, case let .script(header) = Executable.read(work.binary) {
            try BundleRepairs.fixHeader(header, at: work.binary, log: &log)
        }
        if deep {
            var notes = LaunchNotes()
            try notes.compatibility(work, recursive: false)
        } else if !work.correctName {
            warnings.append("The executable name is still wrong. Ultra can fix it.")
        }

        var attributesRemoved = 0, restored = 0
        var nested = [URL]()
        var bundleExecutables = Set<String>()
        let inspectNested = deep || confirmedLocalSigning
        for (item, state) in files {
            // Finder metadata and resource forks are rejected by codesign (Apple QA1940).
            for key in level.signs ? ["com.apple.FinderInfo", "com.apple.ResourceFork"] : [] {
                if getxattr(item.path, key, nil, 0, 0, XATTR_NOFOLLOW) < 0 {
                    if errno == ENOATTR || errno == ENOTSUP { continue }
                    throw Problem("Couldn’t read \(key) on \(item.lastPathComponent).")
                }
                if removexattr(item.path, key, XATTR_NOFOLLOW) == 0 { attributesRemoved += 1 }
                else { throw Problem("Couldn’t clear \(key) on \(item.lastPathComponent).") }
            }
            if state.folder {
                if inspectNested, item != staged,
                   ["app", "appex", "xpc", "framework"].contains(item.pathExtension.lowercased()) {
                    if deep && item.pathExtension.lowercased() != "framework" {
                        try BundleRepairs.repairEntry(item, log: &log, warnings: &warnings)
                    }
                    // codesign treats a bundle's main executable as the bundle itself.
                    // Defer it until all of its children have been processed.
                    let info = item.appendingPathComponent("Contents/Info.plist")
                    if let entry = try? attributes(info), entry.regular, entry.st_size < 16_777_216,
                       let data = try? Data(contentsOf: info),
                       let fields = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String:Any],
                       let main = fields["CFBundleExecutable"] as? String, !main.contains("/") {
                        bundleExecutables.insert(item.path + "/Contents/MacOS/" + main)
                    }
                    nested.append(item)
                }
                continue
            }
            // Finder and FileManager can spell the same directory /var or /private/var.
            let main = state.st_dev == work.originalBinary.st_dev && state.st_ino == work.originalBinary.st_ino
            let helper = item.isHelperPath
            guard main || helper || inspectNested, let kind = Executable.read(item) else { continue }
            var runnable = main
            switch kind {
            case .mach:
                runnable = true
                if inspectNested && !main { nested.append(item) }
            case .script(let header):
                runnable = main || helper
                if deep && !main && helper {
                    try BundleRepairs.fixHeader(header, at: item, log: &log)
                    nested.append(item)
                }
            case .library:
                if inspectNested && (item.pathExtension == "dylib" ||
                    (confirmedLocalSigning && ["node", "so"].contains(item.pathExtension))) { nested.append(item) }
            }
            if runnable && state.st_mode & S_IXUSR == 0 {
                guard chmod(item.path, state.st_mode & 0o777 | S_IXUSR) == 0 else {
                    throw Problem("Can’t restore execute permission on \(item.lastPathComponent).")
                }
                restored += 1
            }
        }
        if level.signs {
            log.append(attributesRemoved == 0 ? "No signing metadata needed clearing." :
                "Cleared \(attributesRemoved) signing-related extended attribute\(attributesRemoved == 1 ? "" : "s").")
        }
        log.append("Restored execute permission on \(restored) file\(restored == 1 ? "" : "s").")
        if level.signs {
            var signed = 0
            for item in nested.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) where !bundleExecutables.contains(item.path) {
                if try signIfNeeded(item, log: &log) { signed += 1 }
            }
            if work.bundle || !work.script {
                if try signIfNeeded(staged, deep: true, log: &log) { signed += 1 }
                log.append(signed > 0 ? "Signed \(signed) item\(signed == 1 ? "" : "s") ad hoc and verified the result." : "Verified the existing signature.")
            }
        }
        if !fm.isExecutableFile(atPath: work.binary.path) {
            throw Problem("Execute permission is still missing. Check the volume’s permissions.")
        }
        guard try DownloadMarker.present(on: staged) == downloaded else {
            throw Problem("Download metadata changed. Original left alone.")
        }
        if removing {
            try clearApprovedDownload(at: staged)
            log.append("Gatekeeper accepted the repaired copy. Removed its quarantine marker.")
        } else if deep && !downloaded {
            log.append("No quarantine marker on the selected item.")
        }
        let quarantined = try DownloadMarker.present(on: staged)
        guard quarantined == (downloaded && !removing) else {
            throw Problem("Couldn’t verify the download metadata. Original left alone.")
        }
        if quarantined && !deep {
            warnings.append("This download is quarantined. macOS may still ask you to approve it in Privacy & Security.")
        }
        try target.recheck()
        let replace = archiveOriginal
        if replace {
            // One atomic swap. The original ends up in our private recovery folder.
            guard renamex_np(staged.path, target.url.path, UInt32(RENAME_SWAP)) == 0 else {
                throw Problem("Couldn’t swap in the repair. \(String(cString: strerror(errno))). Original left alone.")
            }
        } else {
            log.append("Saved a repaired copy. The original is on another volume, read-only or owned by someone else.")
        }
        committed = true
        var report = RepairReport(output: replace ? target.url : staged, archive: folder, inPlace: replace, quarantined: quarantined,
                                  changes: log, warnings: warnings)
        if replace, let id = target.resetID {
            if resetState { moveState(id, into: folder, report: &report) }
            if resetPrivacy {
                do {
                    let result = try Tool("/usr/bin/tccutil", ["reset", "All", id])
                    if result.status == 0 { report.changes.append("Reset privacy permissions for \(id).") }
                    else { report.warnings.append("Privacy reset failed. \(result.message.prefix(350))") }
                } catch { report.warnings.append(error.localizedDescription) }
            }
        } else if resetPrivacy || resetState {
            report.warnings.append("Skipped resets because the original was left in place.")
        }
        if deep {
            do {
                report.diagnostics = .inspect(try Target(report.output), library: library, original: target)
            } catch { report.warnings.append("Couldn’t recheck the result. \(error.localizedDescription)") }
        }
        return report
    }

    // Only the top-level item under review. Never apply this to the bundle inventory.
    private func clearApprovedDownload(at staged: URL) throws {
        let reviewed = try Target(staged)
        guard try DownloadMarker.approved(staged) else {
            throw Problem("Gatekeeper didn’t approve this copy. Nothing was changed. Get a trusted build from the developer.")
        }
        do { try reviewed.recheck() }
        catch { throw Problem("The staged copy changed during the Gatekeeper check. Nothing was changed in the original.") }
        try (staged as NSURL).setResourceValue(NSNull(), forKey: .quarantinePropertiesKey)
    }

    private func inventory(_ root: URL) throws -> [(URL, stat)] {
        var items = [(root, try attributes(root))]
        guard items[0].1.folder else { return items }
        let canonical = root.resolvingSymlinksInPath().path + "/"
        var failure: Error?
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: nil, errorHandler: { _, error in
            failure = error
            return false
        }) else { throw Problem("Can’t inspect the staged app.") }
        for case let item as URL in walk {
            let state = try attributes(item)
            if state.link {
                let link = try fm.destinationOfSymbolicLink(atPath: item.path)
                guard !link.hasPrefix("/"), item.resolvingSymlinksInPath().path.hasPrefix(canonical),
                      fm.fileExists(atPath: item.path) else { throw Problem("Broken or external link at \(item.lastPathComponent).") }
                continue
            }
            guard state.folder || (state.regular && !state.privileged && state.st_nlink == 1) else {
                throw Problem("Unsupported, linked or privileged file in bundle. \(item.lastPathComponent)")
            }
            items.append((item, state))
        }
        if let failure { throw failure }
        return items
    }

    private func signIfNeeded(_ item: URL, deep: Bool = false, log: inout [String]) throws -> Bool {
        let verify = ["--verify", "--strict"] + (deep ? ["--deep"] : []) + [item.path]
        if try Tool("/usr/bin/codesign", verify).status == 0 { return false }
        let signature = try Tool("/usr/bin/codesign", ["-d", "-vv", item.path])
        var options = ["--force", "--sign", "-", "--timestamp=none"]
        var entitlementsFile: URL?
        defer { if let entitlementsFile { try? fm.removeItem(at: entitlementsFile) } }
        if signature.status == 0 {
            if signature.message.split(separator: "\n").contains("Signature=adhoc") {
                options += ["--preserve-metadata=identifier,entitlements,flags"]
            } else {
                guard confirmedLocalSigning else { throw InvalidDeveloperSignature(item: item.lastPathComponent) }
                // A local identity can't claim the developer's team, Keychain groups or
                // provisioned services. Keep sandbox settings and local capabilities.
                let local = try localEntitlements(item)
                if !local.isEmpty {
                    let file = store.appendingPathComponent(UUID().uuidString + ".plist")
                    try PropertyListSerialization.data(fromPropertyList: local, format: .xml, options: 0)
                        .write(to: file, options: .withoutOverwriting)
                    entitlementsFile = file
                    options += ["--entitlements", file.path]
                }
                options += ["--preserve-metadata=identifier"]
                log.append("Replaced the invalid developer signature on \(item.lastPathComponent) with a local signature.")
            }
        } else if !signature.message.contains("not signed at all") {
            throw Problem("Can’t check \(item.lastPathComponent). \(signature.message.prefix(300))")
        }
        let result = try Tool("/usr/bin/codesign", options + [item.path])
        guard result.status == 0 else { throw Problem("Couldn’t sign \(item.lastPathComponent). \(result.message.suffix(450))") }
        let check = try Tool("/usr/bin/codesign", verify)
        guard check.status == 0 else { throw Problem("Verification failed. \(check.message.suffix(450))") }
        return true
    }

    private func localEntitlements(_ item: URL) throws -> [String: Any] {
        var code: SecStaticCode?
        var information: CFDictionary?
        guard SecStaticCodeCreateWithPath(item as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let fields = information as? [String: Any] else {
            throw Problem("Can’t read signing settings on \(item.lastPathComponent).")
        }
        let entitlements = fields[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
        return entitlements.filter { $0.key.hasPrefix("com.apple.security.") && $0.key != "com.apple.security.application-groups" }
    }

    private func moveState(_ id: String, into archive: URL, report: inout RepairReport) {
        let folders = ["Caches/" + id, "Saved Application State/" + id + ".savedState"]
        var count = 0
        for name in folders {
            let source = library.appendingPathComponent(name)
            guard fm.fileExists(atPath: source.path) else { continue }
            do {
                guard try attributes(source.deletingLastPathComponent()).folder, try attributes(source).folder else {
                    throw Problem("Skipped a linked state folder at \(name).")
                }
                let backup = archive.appendingPathComponent("State/" + name)
                try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: source, to: backup)
                count += 1
            } catch { report.warnings.append("Couldn’t archive \(name). \(error.localizedDescription)") }
        }
        report.changes.append("Archived \(count) cache or saved state folder\(count == 1 ? "" : "s").")
    }
}
