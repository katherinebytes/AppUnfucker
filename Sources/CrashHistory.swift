import Foundation
import Darwin

// Only the selected executable's reports. A crash is historical evidence, never an instruction to modify a path.
enum CrashHistory {
    typealias JSON = [String: Any]

    static func latest(for target: Target, library: URL) -> String {
        let directory = library.appendingPathComponent("Logs/DiagnosticReports")
        let none = "No matching local crash report found."
        guard let dir = try? attributes(directory), dir.folder else { return none }
        let names = Set([target.binary.lastPathComponent, target.url.deletingPathExtension().lastPathComponent,
                         target.plist["CFBundleName"] as? String].compactMap { $0 }.filter { !$0.isEmpty })
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return "Couldn’t read your DiagnosticReports folder."
        }
        let candidates = urls.compactMap { url -> (URL, Int)? in
            guard ["ips", "crash"].contains(url.pathExtension),
                  names.contains(where: { url.lastPathComponent.hasPrefix($0 + "-") || url.lastPathComponent.hasPrefix($0 + "_") }),
                  let file = try? attributes(url), file.regular, file.st_nlink == 1, file.st_uid == getuid(),
                  file.st_size <= 8 * 1024 * 1024 else { return nil }
            return (url, file.st_mtimespec.tv_sec)
        }.sorted { $0.1 > $1.1 }
        for (url, stamp) in candidates.prefix(12) {
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { continue }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            guard let bytes = try? handle.read(upToCount: 8 * 1024 * 1024),
                  let result = analyse(bytes, ips: url.pathExtension == "ips", target: target) else { continue }
            let date = Date(timeIntervalSince1970: TimeInterval(stamp)).formatted(date: .abbreviated, time: .shortened)
            return "Last matching crash (\(date))\n\(result)"
        }
        return none
    }

    static func analyse(_ data: Data, ips: Bool, target: Target) -> String? {
        var path: String?, identifier: String?, build: String?
        let evidence: String
        if ips {
            func object(_ bytes: Data) -> JSON? { (try? JSONSerialization.jsonObject(with: bytes)) as? JSON }
            // Apple writes a one-line metadata object, followed by the actual crash object.
            var header = JSON()
            var body = data
            if let nl = data.firstIndex(of: 10), let first = object(data.prefix(upTo: nl)), !first.keys.contains("procPath") {
                header = first
                body = Data(data.suffix(from: nl + 1))
            }
            guard let report = object(body), report["isNonFatal"] as? Bool != true else { return nil }
            let bundle = report["bundleInfo"] as? JSON
            path = report["procPath"] as? String
            identifier = bundle?["CFBundleIdentifier"] as? String ?? header["bundleID"] as? String
            build = bundle?["CFBundleVersion"] as? String ?? header["build_version"] as? String
            let reason = report["termination"] as? JSON
            let exception = report["exception"] as? JSON
            let fields = [reason?["namespace"], reason?["indicator"], exception?["type"], exception?["signal"]]
            let details = reason?["details"] as? [String] ?? []
            evidence = (fields.compactMap { $0 as? String } + details.prefix(8)).joined(separator: "\n")
        } else {
            let lines = String(decoding: data.prefix(65536), as: UTF8.self).components(separatedBy: .newlines)
            func field(_ label: String) -> String? {
                lines.first { $0.hasPrefix(label + ":") }.map { $0.dropFirst(label.count + 1).trimmingCharacters(in: .whitespaces) }
            }
            path = field("Path")
            identifier = field("Identifier")
            evidence = lines.filter { line in
                ["Exception Type:", "Termination Reason:", "Termination Description:", "Library not loaded:", "Dyld Error Message:"]
                    .contains { line.trimmingCharacters(in: .whitespaces).hasPrefix($0) }
            }.joined(separator: "\n")
        }
        guard let path, !evidence.isEmpty else { return nil }
        if let build, let current = target.plist["CFBundleVersion"] as? String, current != build { return nil }
        if let id = target.id, let identifier, id != identifier { return nil }
        let exact = path == target.binary.path || path == "/private" + target.binary.path
            || "/private" + path == target.binary.path
        let redacted = (path.contains("/USER/") || path.contains("/*/") || path.hasPrefix("~/"))
            && path.hasSuffix("/\(target.url.lastPathComponent)/Contents/MacOS/\(target.binary.lastPathComponent)")
            && target.id != nil && target.id == identifier
        guard exact || redacted else { return nil }
        let reason = evidence.uppercased()
        if reason.contains("DYLD") || reason.contains("LIBRARY NOT LOADED") {
            if let range = evidence.range(of: "Library not loaded:", options: .caseInsensitive) {
                let line = evidence[range.upperBound...].prefix(while: { !$0.isNewline }).trimmingCharacters(in: .whitespaces)
                let name = (line as NSString).lastPathComponent
                if !name.isEmpty, name.count <= 100, name.range(of: #"^[\p{L}\p{N} ._+()-]+$"#, options: .regularExpression) != nil {
                    return "The loader couldn’t open \(name). Check the dependency results for this copy."
                }
            }
            return "The dynamic loader stopped the app. Check for missing libraries or a version mismatch."
        }
        if reason.contains("CODESIGN") || reason.contains("CODE SIGNATURE") {
            return "macOS rejected a code signature. Get an intact, signed build from the developer."
        }
        if reason.contains("TCC") { return "A privacy requirement failed. Check the app’s permissions and ask its developer about missing usage descriptions." }
        if reason.contains("EXC_BAD_ACCESS") || reason.contains("SIGSEGV") {
            return "The app accessed invalid memory. If it happens again, send the crash report to its developer."
        }
        if reason.contains("EXC_BAD_INSTRUCTION") || reason.contains("SIGILL") {
            return "The app hit an invalid instruction or trap. Check for an updated build for your Mac."
        }
        if reason.contains("WATCHDOG") || reason.contains("0X8BADF00D") { return "The app stopped responding. A fresh start without saved windows may help." }
        if reason.contains("EXC_RESOURCE") { return "The app exceeded a resource limit. Check Activity Monitor and try an updated version." }
        if reason.contains("SIGABRT") { return "The app aborted. Check for an update and report repeat crashes to its developer." }
        return "No clear cause in the termination details. See the report in Console."
    }
}
