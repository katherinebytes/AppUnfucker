import Foundation

struct LaunchNotes {
    var checks = [String]()
    var warnings = [String]()
    var history: String?

    // Read-only. Nothing here loads a framework, starts the app or runs its interpreter.
    static func inspect(_ target: Target, library: URL, original: Target? = nil) -> Self {
        var notes = Self()
        let fm = FileManager.default
        if !target.correctName {
            notes.warnings.append("The app points to the wrong executable. Ultra can set it to \(target.binary.lastPathComponent).")
        }
        if fm.isExecutableFile(atPath: target.binary.path) {
            notes.checks.append("The main file has execute permission.")
        } else {
            notes.warnings.append("Missing execute permission. Choose Permissions to restore it.")
        }
        do {
            let flag = try DownloadMarker.present(on: target.url)
            notes.checks.append(flag ? "The download has a quarantine marker." : "No quarantine marker on the selected item.")
            if flag {
                if try DownloadMarker.approved(target.url) {
                    notes.checks.append("Gatekeeper accepted this copy.")
                } else {
                    notes.warnings.append("Gatekeeper didn’t approve this download. If you trust the copy, try opening it, then check Privacy & Security for Open Anyway.")
                }
            }
        } catch { notes.warnings.append(error.localizedDescription) }
        if target.bundle || !target.script {
            do {
                let signature = try Tool("/usr/bin/codesign", ["--verify", "--strict", "--deep", target.url.path])
                if signature.status == 0 {
                    notes.checks.append("The code signature passed verification.")
                } else if signature.message.contains("not signed at all") {
                    notes.warnings.append("Unsigned code. Repair can sign a local build ad hoc.")
                } else {
                    notes.warnings.append("Signature verification failed. If you trust this copy, choose Repair or Ultra and review Sign Locally.")
                }
            } catch { notes.warnings.append("Couldn’t verify the signature.") }
        }
        do { try notes.compatibility(target, recursive: true) }
        catch { notes.warnings.append(error.localizedDescription) }
        if target.bundle {
            notes.checkHelpers(target)
            do {
                let links = try FrameworkLinks.inspect(target.url, repair: false)
                if !links.isEmpty { notes.warnings.append("Missing framework links in \(links.joined(separator: ", ")). Ultra can rebuild these.") }
            } catch { notes.warnings.append(error.localizedDescription) }
        }
        notes.history = CrashHistory.latest(for: original ?? target, library: library)
        return notes
    }

    private mutating func checkHelpers(_ target: Target) {
        let fm = FileManager.default
        guard let walk = fm.enumerator(at: target.url, includingPropertiesForKeys: nil) else { return }
        var inspected = 0
        var scanned = 0
        for case let item as URL in walk {
            scanned += 1
            if scanned > 50000 || inspected >= 64 || warnings.count >= 64 {
                warnings.append("Reached the helper scan limit. Some bundled files remain unchecked.")
                break
            }
            if item.lastPathComponent == "Resources" || item.lastPathComponent == "_CodeSignature" {
                walk.skipDescendants()
                continue
            }
            guard item.isHelperPath, let state = try? attributes(item), !state.sameFile(as: target.originalBinary),
                  let image = Executable.read(item, full: true), image.runnable else { continue }
            inspected += 1
            let name = item.lastPathComponent
            if !fm.isExecutableFile(atPath: item.path) { warnings.append("\(name) needs execute permission.") }
            switch image {
            case .script(let header):
                if header.hasBOM || header.crlf { warnings.append("\(name) has a broken interpreter line. Ultra can fix it.") }
                if !fm.isExecutableFile(atPath: header.interpreter) { warnings.append("\(name) needs \(header.interpreter).") }
            case .mach:
                guard let slice = image.preferredSlice else {
                    warnings.append("\(name) has no compatible Mac build.")
                    continue
                }
                do {
                    var graph = Dependencies(arch: slice.arch, recursive: true)
                    graph.visit(try slice.imports(), loader: item, inherited: [])
                    warnings += graph.warnings.map { "\(name) — " + $0 }
                } catch { warnings.append("\(name) — \(error.localizedDescription)") }
            case .library: break
            }
        }
        if inspected > 0 { checks.append("Checked \(inspected) bundled helper\(inspected == 1 ? "" : "s").") }
    }

    mutating func compatibility(_ target: Target, recursive: Bool) throws {
        guard let image = Executable.read(target.binary, full: true) else { throw Problem("Can’t read the executable headers.") }
        let requirements = target.plist["LSMinimumSystemVersionByArchitecture"] as? [String: String]
        let archMinimum = image.preferredSlice.flatMap { requirements?[$0.arch] }
        if let minimum = archMinimum ?? target.plist["LSMinimumSystemVersion"] as? String,
           !ProcessInfo.processInfo.isOperatingSystemAtLeast(version(minimum)) {
            throw Problem("This app requires macOS \(minimum) or later.")
        }
        switch image {
        case .library: throw Problem("Choose the executable instead of its library.")
        case .script(let header):
            if header.hasBOM { warnings.append("A UTF-8 byte order mark hides the interpreter line. Repair can remove it.") }
            if header.crlf { warnings.append("The interpreter line ends in a carriage return. Repair can fix it.") }
            let fm = FileManager.default
            guard fm.isExecutableFile(atPath: header.interpreter) else {
                throw Problem("The script needs \(header.interpreter). Install its interpreter first.")
            }
            checks.append("Found \(header.interpreter).")
            if header.interpreter == "/usr/bin/env" {
                let args = header.arguments.drop(while: { $0 == "-S" || $0 == "-i" })
                if let name = args.first, !name.hasPrefix("-"), !name.contains("="), !name.contains("/") {
                    let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin").split(separator: ":")
                    if let path = paths.first(where: { $0.hasPrefix("/") && fm.isExecutableFile(atPath: "\($0)/\(name)") }) {
                        checks.append("Found \(name) in \(path).")
                    } else {
                        warnings.append("The current PATH has no \(name). Check the interpreter available to the app at launch.")
                    }
                } else { warnings.append("Check the arguments to /usr/bin/env. The interpreter couldn’t be identified.") }
            }
        case .mach:
            guard let slice = image.preferredSlice else { throw Problem("This CPU can’t run the selected binary. Get a compatible Mac build.") }
            #if arch(arm64)
            if slice.arch == "x86_64" { warnings.append("Intel build. You’ll need Rosetta on Apple silicon.") }
            #endif
            let imports = try slice.imports()
            checks.append("Checked \(slice.arch) and the minimum macOS version.")
            var graph = Dependencies(arch: slice.arch, recursive: recursive)
            graph.visit(imports, loader: target.binary, inherited: [])
            warnings += graph.warnings
            if recursive {
                let count = graph.visited.count
                checks.append("Inspected \(count) local librar\(count == 1 ? "y" : "ies") used by the main executable.")
            }
        }
    }
}

// Resolve dyld tokens per importing image. Never use our own working directory as a search path.
private struct Dependencies {
    let arch: String
    let recursive: Bool
    private var main = ""
    var visited = Set<String>()
    var warnings = [String]()
    private var remaining = 4096

    init(arch: String, recursive: Bool) {
        self.arch = arch
        self.recursive = recursive
    }

    mutating func visit(_ imports: Slice.Imports, loader: URL, inherited: [String], depth: Int = 0) {
        let base = loader.deletingLastPathComponent().path
        if depth == 0 { main = base }
        func expand(_ path: String) -> String? {
            for (token, replacement) in [("@loader_path", base), ("@executable_path", main)] {
                if path == token || path.hasPrefix(token + "/") { return replacement + path.dropFirst(token.count) }
            }
            return path.hasPrefix("/") ? path : nil
        }
        guard depth <= 32, imports.paths.count <= 128 else {
            warnings.append("Stopped at a very deep library search path in \(loader.lastPathComponent).")
            return
        }
        let paths = (imports.paths.compactMap(expand) + inherited).prefix(256)
        for library in imports.libraries {
            guard remaining > 0, visited.count < 512, warnings.count < 32 else {
                if remaining != -1 { warnings.append("Reached the library scan limit. Some dependencies remain unchecked.") }
                remaining = -1
                return
            }
            remaining -= 1
            let candidates = library.hasPrefix("@rpath/") ? paths.map { $0 + library.dropFirst(6) } : [expand(library)].compactMap { $0 }
            var found = false
            for path in candidates {
                let url = URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL
                // macOS ships many system libraries solely in the dyld shared cache.
                if url.path.hasPrefix("/System/") || url.path.hasPrefix("/usr/lib/") { found = true; break }
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                let file = url.resolvingSymlinksInPath()
                guard (try? attributes(file))?.regular == true else { continue }
                found = true
                guard recursive, visited.insert(file.path).inserted else { break }
                guard case .library(let slices) = Executable.read(file, full: true) else {
                    warnings.append("\(file.lastPathComponent) isn’t a readable 64-bit Mac library. Get a complete build.")
                    break
                }
                guard let slice = slices.first(where: { $0.arch == arch }) else {
                    warnings.append("\(file.lastPathComponent) has no \(arch) slice for \(loader.lastPathComponent). Get a matching build.")
                    break
                }
                do {
                    try visit(slice.imports(), loader: file, inherited: Array(paths), depth: depth + 1)
                } catch { warnings.append("\(file.lastPathComponent) — \(error.localizedDescription)") }
                break
            }
            if !found {
                warnings.append("\(loader.lastPathComponent) needs \(library.prefix(240)). Couldn’t locate it. Reinstall the missing dependency or get a complete build.")
            }
        }
    }
}

extension URL {
    var isHelperPath: Bool {
        let path = self.path
        guard let root = path.range(of: "/Contents/", options: .backwards) else { return false }
        let relative = path[root.upperBound...]
        return ["MacOS/", "Helpers/", "Library/LaunchServices/", "Library/LoginItems/"]
            .contains(where: { relative.hasPrefix($0) })
    }
}
