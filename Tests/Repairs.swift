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
            fflush(stdout)
        }
        func reject(_ title: String, _ run: () throws -> Void) throws {
            do { try run() } catch { try check(title, true); return }
            throw Problem("Expected rejection — " + title)
        }
        func fix(_ file: URL, _ level: Level, state: Bool = false, confirm: Bool = false) throws -> RepairReport {
            try Repair(target: Target(file), level: level, resetState: state, resetPrivacy: false,
                       confirmedQuarantineRemoval: confirm, library: library).run()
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
        try check("Ultra preserves quarantine", try DownloadMarker.present(on: bin) && result.quarantined && !result.warnings.isEmpty)
        try reject("Ultra+ requires confirmation for this item") { _ = try fix(bin, .ultraPlus) }
        try reject("other modes cannot remove quarantine") { _ = try fix(bin, .ultra, confirm: true) }
        let quarantinedBinary = try Target(bin)
        do {
            _ = try fix(bin, .ultraPlus, confirm: true)
            throw Problem("Expected assessment to reject the ad hoc test executable")
        } catch let problem as Problem where problem.localizedDescription.contains("Gatekeeper") {
            try check("rejected executable stays quarantined", try DownloadMarker.present(on: bin))
        }
        try quarantinedBinary.recheck()
        let script = root.appendingPathComponent("z.command")
        try Data("#!/bin/sh\r\necho OK\n".utf8).write(to: script)
        _ = try fix(script, .ultra)
        try check("fixes CRLF and runs our own script", try Tool(script.path, []).message == "OK")
        let clean = try fix(script, .ultraPlus)
        try check("Ultra+ reports a missing marker", !clean.quarantined && clean.changes.contains("No quarantine marker on the selected item."))
        try reject("confirmation can’t carry over to another item") { _ = try fix(script, .ultraPlus, confirm: true) }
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
        try check("mark synthetic app as downloaded", setxattr(app.path, "com.apple.quarantine", flag, flag.utf8.count, 0, 0) == 0)
        let existing = try Target(app)
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        try reject("Gatekeeper rejection stops Ultra+ on an app") {
            _ = try fix(app, .ultraPlus, state: true, confirm: true)
        }
        try existing.recheck()
        try check("failed approval leaves state and marker intact", try DownloadMarker.present(on: app) && fm.fileExists(atPath: cache.path))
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
        try check("8 distinct stops with stable shortcuts", Level.allCases.count == 8 && Set(Level.allCases.map(\.key)).count == 8 &&
                  Level.ultra.key == "4" && Level.ultraPlus.key == "5" && Level.ultraPlusPlus.key == "6")
        let permFile = root.appendingPathComponent("Permissions")
        try fm.copyItem(at: source, to: permFile)
        let bytesBefore = try Data(contentsOf: permFile)
        try check("permissions test metadata", setxattr(permFile.path, "com.apple.FinderInfo", "TEXTTEST000000000000000000000000", 32, 0, 0) == 0)
        try check("prepare permission test", chmod(permFile.path, 0o644) == 0)
        let noChanges = try Target(permFile)
        let repairDir = Repair(target: noChanges, level: .check, resetState: false, resetPrivacy: false, library: library).store
        let beforeCheck = try fm.contentsOfDirectory(atPath: repairDir.path).count
        let scanned = try fix(permFile, .check)
        try noChanges.recheck()
        try check("check only diagnoses the missing bit", scanned.diagnostics?.warnings.contains(where: { $0.contains("Missing execute") }) == true)
        try check("no archive on read-only scan", scanned.changes.isEmpty && (try fm.contentsOfDirectory(atPath: repairDir.path).count) == beforeCheck)
        try reject("no resets in check mode") { _ = try fix(permFile, .check, state: true) }
        try reject("permissions only never runs resets") { _ = try fix(permFile, .permissionsOnly, state: true) }
        _ = try fix(permFile, .permissionsOnly)
        try check("permissions only keeps Finder info", getxattr(permFile.path, "com.apple.FinderInfo", nil, 0, 0, 0) == 32)
        try check("permissions only preserves signed bytes", try Data(contentsOf: permFile) == bytesBefore && fm.isExecutableFile(atPath: permFile.path))
        let bom = root.appendingPathComponent("Stray BOM")
        let dirty = Data("\u{FEFF}#!/bin/sh\r\nprintf 'CLEAN'\n#keep\r\n".utf8)
        try dirty.write(to: bom)
        let bomScan = try fix(bom, .check)
        try check("check detects both header issues", bomScan.diagnostics?.warnings.filter { $0.contains("Ultra") }.count == 2)
        let bomReport = try fix(bom, .ultraPlusPlus)
        try check("Ultra++ removes BOM and CR from header only", try Data(contentsOf: bom) == Data("#!/bin/sh\nprintf 'CLEAN'\n#keep\r\n".utf8))
        try check("original script archived byte for byte", try Data(contentsOf: bomReport.archive.appendingPathComponent(bom.lastPathComponent)) == dirty)
        try check("fixed script runs", try Tool(bom.path, []).message == "CLEAN")
        try check("checks run on repaired output", bomReport.diagnostics?.warnings.isEmpty == true)
        let interpreter = root.appendingPathComponent("EnvTest")
        try Data("#!/usr/bin/env auf_no_such_interpreter\n".utf8).write(to: interpreter)
        try check("checks the actual env command", try fix(interpreter, .check).diagnostics?.warnings.contains { $0.contains("auf_no_such_interpreter") } == true)
        try reject("Ultra++ requires per-file quarantine confirmation") { _ = try fix(app, .ultraPlusPlus) }
        let quarantineBefore = try Target(bin)
        try reject("Ultra++ refuses rejected downloads") { _ = try fix(bin, .ultraPlusPlus, confirm: true) }
        try quarantineBefore.recheck()
        try check("rejected download remains quarantined", try DownloadMarker.present(on: bin))

        let libraries = source.deletingLastPathComponent().appendingPathComponent("libraries")
        func makeApp(_ name: String, at folder: URL? = nil, entry: String? = nil) throws -> URL {
            let bundle = (folder ?? root).appendingPathComponent(name + ".app")
            let contents = bundle.appendingPathComponent("Contents")
            try fm.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
            try fm.createDirectory(at: contents.appendingPathComponent("Frameworks"), withIntermediateDirectories: true)
            try fm.copyItem(at: libraries.appendingPathComponent(name), to: contents.appendingPathComponent("MacOS/" + name))
            let fields = ["CFBundleExecutable": entry ?? name, "CFBundleIdentifier":"xyz.k8i." + name,
                          "CFBundleVersion": "4", "CFBundleName": name]
            try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            return bundle
        }
        let tree = try makeApp("Tree")
        let chosen = try Target(tree)
        _ = try fix(tree, .check)
        try check("simulate delayed picker metadata", setxattr(tree.path, "xyz.k8i.picker", "1", 1, 0, 0) == 0)
        let reviewed = try chosen.snapshotForReview()
        try reviewed.recheck()
        try check("review refreshes directory-only metadata", reviewed.original.sameFile(as: try attributes(tree)))
        try reject("confirmation remains bound to the reviewed snapshot") { try chosen.recheck() }
        let plistBytes = try Data(contentsOf: reviewed.infoFile)
        try plistBytes.write(to: reviewed.infoFile, options: .atomic)
        try reject("reject replaced Info.plist even with same bundle ID") { _ = try reviewed.snapshotForReview() }
        try reject("no refresh of modified binaries") { _ = try old.snapshotForReview() }
        let frameworks = tree.appendingPathComponent("Contents/Frameworks")
        try fm.copyItem(at: libraries.appendingPathComponent("libBranch.dylib"), to: frameworks.appendingPathComponent("libBranch.dylib"))
        let leaf = frameworks.appendingPathComponent("libLeaf.dylib")
        let missing = try fix(tree, .check)
        try check("traces missing transitive dylib", missing.diagnostics?.warnings.contains { $0.contains("libBranch") && $0.contains("libLeaf") } == true)
        #if arch(arm64)
        let wrongArch = "x86_64"
        #else
        let wrongArch = "arm64"
        #endif
        try check("make wrong-architecture fixture", try Tool("/usr/bin/lipo", [libraries.appendingPathComponent("libLeaf.dylib").path,
                                          "-thin",wrongArch,"-output",leaf.path]).status == 0)
        try check("detect wrong-architecture dylib", try fix(tree, .check).diagnostics?.warnings.contains { $0.contains("libLeaf") && $0.contains("slice") } == true)
        try fm.removeItem(at: leaf)
        try fm.copyItem(at: libraries.appendingPathComponent("libLeaf.dylib"), to: leaf)
        let treeFixed = try fix(tree, .ultraPlusPlus)
        try check("two-hop resolution uses importer paths", treeFixed.diagnostics?.checks.contains { $0.contains("2 local libraries") } == true && treeFixed.diagnostics?.warnings.isEmpty == true)
        try check("repaired executable loads both libraries", try Tool(Target(tree).binary.path, []).status == 0)

        let orchard = try makeApp("Orchard", entry: "OldName")
        let framework = orchard.appendingPathComponent("Contents/Frameworks/Fruit.framework")
        let versionA = framework.appendingPathComponent("Versions/A")
        try fm.createDirectory(at: versionA.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try fm.copyItem(at: libraries.appendingPathComponent("Fruit"), to: versionA.appendingPathComponent("Fruit"))
        let fplist = ["CFBundleIdentifier":"xyz.k8i.Fruit", "CFBundlePackageType":"FMWK", "CFBundleExecutable":"Fruit", "CFBundleVersion":"1"]
        try PropertyListSerialization.data(fromPropertyList: fplist, format: .xml, options: 0)
            .write(to: versionA.appendingPathComponent("Resources/Info.plist"))
        let nestedApp = try makeApp("Tree", at: orchard.appendingPathComponent("Contents/Helpers"), entry: "Stale")
        for dylib in ["libBranch.dylib", "libLeaf.dylib"] {
            try fm.copyItem(at: libraries.appendingPathComponent(dylib), to: nestedApp.appendingPathComponent("Contents/Frameworks/" + dylib))
        }
        let scriptHelper = orchard.appendingPathComponent("Contents/Helpers/Run")
        try dirty.write(to: scriptHelper)
        let beforeLinks = try fix(orchard, .check)
        try check("detects recoverable framework links", beforeLinks.diagnostics?.warnings.contains { $0.contains("Missing framework links") } == true)
        try check("check only flags a helper header", beforeLinks.diagnostics?.warnings.contains { $0.contains("Run has a broken interpreter") } == true)
        let current = framework.appendingPathComponent("Versions/Current")
        try check("check keeps missing links missing", !fm.fileExists(atPath: current.path))
        let otherVersion = framework.appendingPathComponent("Versions/B")
        try fm.createDirectory(at: otherVersion, withIntermediateDirectories: true)
        try check("never guesses between versions", try FrameworkLinks.inspect(orchard, repair: true).isEmpty && !fm.fileExists(atPath: current.path))
        try fm.removeItem(at: otherVersion)
        let rebuilt = try fix(orchard, .ultraPlusPlus)
        try check("checks both embedded executables after repair", rebuilt.diagnostics?.checks.contains("Checked 2 bundled helpers.") == true)
        try check("restored framework links point inside version A", try fm.destinationOfSymbolicLink(atPath: current.path) == "A"
                  && fm.destinationOfSymbolicLink(atPath: framework.appendingPathComponent("Fruit").path) == "Versions/Current/Fruit"
                  && fm.destinationOfSymbolicLink(atPath: framework.appendingPathComponent("Resources").path) == "Versions/Current/Resources")
        try check("launches the repaired test app executable", try Tool(Target(orchard).binary.path, []).status == 0)
        try check("fixed nested script runs", try Tool(scriptHelper.path, []).message == "CLEAN")
        try check("repairs app entry and package type", try Target(orchard).correctName && Target(orchard).plist["CFBundlePackageType"] as? String == "APPL")
        let nestedPlist = try PropertyListSerialization.propertyList(from: Data(contentsOf: nestedApp.appendingPathComponent("Contents/Info.plist")), format: nil) as? [String:Any]
        try check("embedded app entry repaired", nestedPlist?["CFBundleExecutable"] as? String == "Tree")
        try check("repaired framework passes verification", try Tool("/usr/bin/codesign", ["--verify","--strict","--deep",orchard.path]).status == 0)
        try check("repaired links clear the dependency warning", rebuilt.diagnostics?.warnings.isEmpty == true)
        try check("framework link repair is idempotent", try FrameworkLinks.inspect(orchard, repair: true).isEmpty)

        let reports = library.appendingPathComponent("Logs/DiagnosticReports")
        try fm.createDirectory(at: reports, withIntermediateDirectories: true)
        let treeTarget = try Target(tree)
        func crash(_ name: String, _ path: String, _ build: String = "4", id: String = "xyz.k8i.Tree") throws {
            let report: [String: Any] = ["procPath":path, "bundleInfo":["CFBundleVersion":build,"CFBundleIdentifier":id],
                         "termination":["namespace":"DYLD", "details":["Library not loaded: @rpath/libPrivate.dylib", "tried: /private/PERSONAL-DATA"]]]
            var data = Data("{\"bug_type\":\"309\"}\n".utf8)
            data.append(try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted]))
            try data.write(to: reports.appendingPathComponent("Tree-" + name + ".ips"))
        }
        try crash("wrongpath", "/Applications/Tree.app/Contents/MacOS/Tree")
        try crash("old", treeTarget.binary.path, "3")
        try crash("wrongid", treeTarget.binary.path, id: "xyz.k8i.Other")
        try Data("garbage".utf8).write(to: reports.appendingPathComponent("Tree-malformed.ips"))
        try check("unrelated and malformed reports ignored", CrashHistory.latest(for: treeTarget, library: library).contains("No matching"))
        try crash("now", treeTarget.binary.path)
        let history = CrashHistory.latest(for: treeTarget, library: library)
        try check("parses two-object IPS, omits private details", history.contains("libPrivate.dylib") && !history.contains("PERSONAL-DATA"))
        let legacy = Data("Path: \(treeTarget.binary.path)\nIdentifier: xyz.k8i.Tree\nException Type: EXC_BAD_ACCESS (SIGSEGV)\n".utf8)
        try check("legacy crash report", CrashHistory.analyse(legacy, ips: false, target: treeTarget)?.contains("invalid memory") == true)
        let postCrash = try fix(tree, .ultraPlusPlus)
        try check("Ultra++ includes the matching crash without treating it as a current failure", postCrash.diagnostics?.history?.contains("libPrivate") == true && postCrash.diagnostics?.warnings.isEmpty == true)
        // Supply a signed, notarised app. Only the temporary copy is marked or repaired.
        if let index = CommandLine.arguments.firstIndex(of: "--gatekeeper") {
            guard CommandLine.arguments.indices.contains(index + 1) else {
                throw Problem("Supply the path to a notarised Mac app after --gatekeeper.")
            }
            let sourceApp = try Target(URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            guard sourceApp.bundle else { throw Problem("Choose a Mac app bundle.") }
            let sample = root.appendingPathComponent(sourceApp.url.lastPathComponent)
            let baseline = root.appendingPathComponent("Ultra.app")
            // Use the same clean input for each level. An atomic swap can trigger a
            // delayed directory timestamp update on the previous level's output.
            let advanced = root.appendingPathComponent("UltraPlusPlus.app")
            for file in [sample, baseline, advanced] {
                try fm.copyItem(at: sourceApp.url, to: file)
            }
            let marker = "com.apple.quarantine"
            let nested = sample.appendingPathComponent("Contents/Info.plist")
            for file in [sample, nested, baseline, advanced] {
                try check("mark temporary copy", setxattr(file.path, marker, flag, flag.utf8.count, 0, 0) == 0)
            }
            let normal = try fix(baseline, .ultra)
            try check("ordinary Ultra keeps the download marker", normal.quarantined && (try DownloadMarker.present(on: baseline)))
            let plus = try fix(sample, .ultraPlus, confirm: true)
            let backup = plus.archive.appendingPathComponent(sample.lastPathComponent)
            try check("Ultra+ clears an approved app's root marker", try !DownloadMarker.present(on: sample) && !plus.quarantined)
            try check("original copy keeps the marker", try DownloadMarker.present(on: backup))
            try check("embedded metadata stays intact", try DownloadMarker.present(on: nested))
            try check("developer signature is still valid", try Tool("/usr/bin/codesign", ["--verify","--strict","--deep",sample.path]).status == 0)
            let deep = try fix(advanced, .ultraPlusPlus, confirm: true)
            try check("Ultra++ reviews approved downloads and runs diagnostics", !deep.quarantined && deep.diagnostics != nil)
            try check("Ultra++ preserves the original marker", try DownloadMarker.present(on: deep.archive.appendingPathComponent(advanced.lastPathComponent)))
            try check("Ultra++ preserves the developer signature", try Tool("/usr/bin/codesign", ["--verify","--strict","--deep",advanced.path]).status == 0)
            try check("keeps the original developer identity", try Tool("/usr/bin/codesign", ["-d","-vv",advanced.path]).message.contains("Authority=Developer ID Application"))
            try sourceApp.recheck()
        }
        print("\(passed) checks passed")
    }
}
