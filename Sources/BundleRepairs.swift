import Foundation
import Darwin

enum FrameworkLinks {
    // A versioned Mac framework has a single Current link and public aliases.
    // Only reconstruct missing names when the real version and its metadata agree.
    static func inspect(_ app: URL, repair: Bool) throws -> [String] {
        let fm = FileManager.default
        var failure: Error?
        guard let walk = fm.enumerator(at: app, includingPropertiesForKeys: nil, errorHandler: { _, error in
            failure = error
            return false
        }) else { throw Problem("Can’t inspect the framework folders.") }
        var fixed = [String]()
        for case let framework as URL in walk {
            guard framework.pathExtension == "framework", framework.path.contains("/Contents/Frameworks/"),
                  try attributes(framework).folder else { continue }
            let versions = framework.appendingPathComponent("Versions")
            guard (try? attributes(versions))?.folder == true else { continue }
            let children = try fm.contentsOfDirectory(at: versions, includingPropertiesForKeys: nil)
            let choices = children.filter { $0.lastPathComponent != "Current" && (try? attributes($0))?.folder == true }
            guard choices.count == 1, let version = choices.first, !version.lastPathComponent.hasPrefix(".") else { continue }
            let name = framework.deletingPathExtension().lastPathComponent
            guard ![".", "..", "Resources", "Versions", ""].contains(name) else { continue }
            let resources = version.appendingPathComponent("Resources")
            let binary = version.appendingPathComponent(name)
            let info = resources.appendingPathComponent("Info.plist")
            guard (try? attributes(resources))?.folder == true,
                  let entry = try? attributes(info), entry.regular, entry.st_size < 4_194_304,
                  let data = try? Data(contentsOf: info),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  plist["CFBundlePackageType"] as? String == "FMWK", plist["CFBundleExecutable"] as? String == name,
                  case .library = Executable.read(binary) else { continue }
            let links = [(versions.appendingPathComponent("Current"), version.lastPathComponent),
                         (framework.appendingPathComponent(name), "Versions/Current/" + name),
                         (framework.appendingPathComponent("Resources"), "Versions/Current/Resources")]
            var missing = [(URL, String)]()
            var conflict = false
            for (url, destination) in links {
                var state = stat()
                if lstat(url.path, &state) == 0 {
                    if !state.link || (try? fm.destinationOfSymbolicLink(atPath: url.path)) != destination { conflict = true }
                } else if errno == ENOENT { missing.append((url, destination)) }
                else { throw Problem("Can’t inspect \(framework.lastPathComponent).") }
            }
            guard !conflict, !missing.isEmpty else { continue }
            if repair {
                for (link, destination) in missing {
                    try fm.createSymbolicLink(atPath: link.path, withDestinationPath: destination)
                }
            }
            fixed.append(framework.lastPathComponent)
        }
        if let failure { throw failure }
        return fixed.sorted()
    }
}

enum BundleRepairs {
    static func repairEntry(_ app: URL, log: inout [String], warnings: inout [String]) throws {
        let contents = app.appendingPathComponent("Contents")
        let mac = contents.appendingPathComponent("MacOS")
        let info = contents.appendingPathComponent("Info.plist")
        guard (try? attributes(contents))?.folder == true, (try? attributes(mac))?.folder == true,
              let meta = try? attributes(info), meta.regular, meta.st_size < 16_777_216,
              var plist = try? PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil) as? [String: Any] else { return }
        let name = plist["CFBundleExecutable"] as? String ?? ""
        guard !name.contains("/"), !name.contains("\0"), name != ".", name != ".." else {
            throw Problem("Unsafe CFBundleExecutable in \(app.lastPathComponent).")
        }
        var changed = false
        if name.isEmpty || Executable.read(mac.appendingPathComponent(name))?.runnable != true {
            let choices = try FileManager.default.contentsOfDirectory(at: mac, includingPropertiesForKeys: nil)
                .filter { Executable.read($0)?.runnable == true }
            if choices.count == 1, let binary = choices.first {
                plist["CFBundleExecutable"] = binary.lastPathComponent
                log.append("Set \(app.lastPathComponent)’s executable to \(binary.lastPathComponent).")
                changed = true
            } else {
                warnings.append("Couldn’t identify a single executable for \(app.lastPathComponent). Get a complete build.")
            }
        }
        if app.pathExtension.lowercased() == "app", plist["CFBundlePackageType"] == nil,
           try Tool("/usr/bin/codesign", ["--verify", "--strict", app.path]).status != 0 {
            plist["CFBundlePackageType"] = "APPL"
            log.append("Restored the app package type for \(app.lastPathComponent).")
            changed = true
        }
        if changed {
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: info)
        }
    }

    static func fixHeader(_ header: ScriptHeader, at file: URL, removeBOM: Bool, log: inout [String]) throws {
        guard header.crlf || (header.hasBOM && removeBOM) else { return }
        guard try attributes(file).st_size <= 32 * 1024 * 1024 else {
            throw Problem("The script is too large to safely rewrite its header.")
        }
        var data = try Data(contentsOf: file)
        if header.crlf {
            let newline = data.firstIndex(of: 10) ?? data.endIndex
            guard newline > 0, data[newline - 1] == 13 else { throw Problem("The script header changed.") }
            data.remove(at: newline - 1)
        }
        if header.hasBOM && removeBOM { data.removeFirst(3) }
        // Leave the payload byte-for-byte intact, including CRLF in embedded data.
        try data.write(to: file)
        log.append("Fixed the interpreter line in \(file.lastPathComponent).")
    }
}
