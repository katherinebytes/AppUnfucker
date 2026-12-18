import Foundation
import Darwin

@main
struct Tests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("UnfuckerTest-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let library = root.appendingPathComponent("Library")
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        var passed = 0
        func check(_ title: String, _ condition: @autoclosure () throws -> Bool) throws {
            guard try condition() else { throw Problem("FAILED — " + title) }
            passed += 1
            print("✓", title)
        }
        func reject(_ title: String, _ run: () throws -> Void) throws {
            do { try run() } catch { try check(title, true); return }
            throw Problem("Expected rejection — " + title)
        }
        func fix(_ file: URL, _ level: Level, state: Bool = false) throws -> RepairReport {
            try Repair(target: Target(file), level: level, resetState: state, resetPrivacy: false, library: library).run()
        }
        let bin = root.appendingPathComponent("Hello '$(exit 2)'")
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        try fm.copyItem(at: source, to: bin)
        try check("fixture has both architectures", {
            if case .mach(let slices) = Executable.read(bin) { return slices.count == 2 }
            return false
        }())
        try check("remove fixture signature", try Tool("/usr/bin/codesign", ["--remove-signature", bin.path]).status == 0)
        try check("prepare missing execute bit", chmod(bin.path, 0o644) == 0)
        try check("attach Finder metadata", setxattr(bin.path, "com.apple.FinderInfo", "TEXTTEST000000000000000000000000", 32, 0, 0) == 0)
        let flag = "0081;60479401;Fixture;"
        try check("attach quarantine", setxattr(bin.path, "com.apple.quarantine", flag, flag.utf8.count, 0, 0) == 0)
        let light = try fix(bin, .light)
        try check("light clears Finder metadata", getxattr(bin.path, "com.apple.FinderInfo", nil, 0, 0, 0) < 0)
        try check("light leaves permissions alone", !fm.isExecutableFile(atPath: bin.path))
        let original = light.archive.appendingPathComponent(bin.lastPathComponent)
        try check("original retains metadata", getxattr(original.path, "com.apple.FinderInfo", nil, 0, 0, 0) == 32)
        _ = try fix(bin, .normal)
        try check("normal signs unsigned executable", try Tool("/usr/bin/codesign", ["--verify", "--strict", bin.path]).status == 0)
        let result = try fix(bin, .ultra)
        try check("ultra restores execute permission", fm.isExecutableFile(atPath: bin.path))
        try check("quarantine survives every level", getxattr(bin.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0 && !result.warnings.isEmpty)
        let script = root.appendingPathComponent("z.command")
        try Data("#!/bin/sh\r\necho OK\n".utf8).write(to: script)
        _ = try fix(script, .ultra)
        try check("fixes CRLF and runs our own script", try Tool(script.path, []).message == "OK")
        let app = root.appendingPathComponent("Fixture.app")
        let exe = app.appendingPathComponent("Contents/MacOS/Test")
        try fm.createDirectory(at: exe.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: exe)
        let id = "xyz.k8i.test-" + UUID().uuidString
        func plist(_ name: String, id: String, minimum: String = "13.0") throws {
            let fields = ["CFBundleExecutable":name, "CFBundleIdentifier":id, "CFBundleName":"Fixture",
                          "CFBundlePackageType":"APPL", "LSMinimumSystemVersion":minimum]
            try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
                .write(to: app.appendingPathComponent("Contents/Info.plist"))
        }
        try plist("../../bad", id: id)
        try reject("path traversal in plist") { _ = try Target(app) }
        try plist("Test", id: "../bad")
        try check("refuses malicious reset ID", try Target(app).resetID == nil)
        try plist("Test", id: "com.apple.Finder")
        try check("refuses Apple reset ID", try Target(app).resetID == nil)
        try plist("Test", id: id, minimum: "999.0")
        try reject("refuses incompatible deployment target") { _ = try fix(app, .ultra) }
        try plist("Wrong", id: id)
        try reject("ordinary modes don’t guess") { _ = try fix(app, .really) }
        try check("remove executable bit", chmod(exe.path, 0o644) == 0)
        let cache = library.appendingPathComponent("Caches/" + id)
        let saved = library.appendingPathComponent("Saved Application State/" + id + ".savedState")
        let unrelated = library.appendingPathComponent("Caches/xyz.k8i.other")
        for dir in [cache, saved, unrelated] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        let report = try fix(app, .ultra, state: true)
        try check("Ultra fixes executable name", try Target(app).correctName)
        try check("fixed app passes strict verification", try Tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]).status == 0)
        try check("fixture executable really runs", try Tool(exe.path, []).message == "OK")
        try check("moves targeted state only", !fm.fileExists(atPath: cache.path) && !fm.fileExists(atPath: saved.path) && fm.fileExists(atPath: unrelated.path))
        try check("cache recovery", fm.fileExists(atPath: report.archive.appendingPathComponent("State/Caches/" + id).path))
        let resource = app.appendingPathComponent("Contents/Resources/photo.png")
        try fm.createDirectory(at: resource.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("test".utf8).write(to: resource)
        _ = try fix(app, .really)
        try check("re-signs broken local signature, leaves resources non-executable", !fm.isExecutableFile(atPath: resource.path) && (try Tool("/usr/bin/codesign", ["--verify", "--strict", app.path])).status == 0)
        let helper = app.appendingPathComponent("Contents/Helpers/Tiny Helper")
        try fm.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: helper)
        try check("remove fixture helper signature", try Tool("/usr/bin/codesign", ["--remove-signature",helper.path]).status == 0)
        try check("strip helper permission", chmod(helper.path, 0o644) == 0)
        _ = try fix(app, .ultra)
        try check("restored helper runs", try Tool(helper.path, []).message == "OK")
        try check("nested code is signed", try Tool("/usr/bin/codesign", ["--verify", "--strict", helper.path]).status == 0)
        try check("outer app is signed", try Tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]).status == 0)
        let broken = root.appendingPathComponent("bad-script.command")
        try Data("#!/no/such/interpreter\nexit 1\n".utf8).write(to: broken)
        try reject("missing script interpreter") { _ = try fix(broken, .ultra) }
        try check("original script still untouched", !fm.isExecutableFile(atPath: broken.path))
        let inside = app.appendingPathComponent("Contents/Resources/local-link")
        try fm.createSymbolicLink(atPath: inside.path, withDestinationPath: "photo.png")
        _ = try fix(app, .ultra)
        try check("keeps an internal relative link", try fm.destinationOfSymbolicLink(atPath: inside.path) == "photo.png")
        let link = app.appendingPathComponent("Contents/Resources/link")
        try fm.createSymbolicLink(at: link, withDestinationURL: script)
        let before = try Data(contentsOf: exe)
        try reject("external symlink in package") { _ = try fix(app, .ultra) }
        try check("failed repair leaves source intact", try Data(contentsOf: exe) == before && fm.fileExists(atPath: link.path))
        try reject("binary inside an app") { _ = try Target(exe) }
        try reject("system executable") { _ = try Target(URL(fileURLWithPath: "/bin/ls")) }
        try reject("random text file") { _ = try Target(resource) }
        let old = try Target(script)
        try Data("#!/bin/sh\necho CHANGED\n".utf8).write(to: script)
        try reject("target replaced after selection") { try old.recheck() }
        print("\(passed) checks passed")
    }
}
