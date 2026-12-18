import Foundation

enum Level: Int, CaseIterable {
    case check, light, permissionsOnly, normal, really, ultra, ultraPlus, ultraPlusPlus

    static let recommended = Level.really

    var title: String {
        ["Check only", "Lightly Fucked", "Permissions", "Fucked", "REALLY Fucked", "Ultra", "Ultra+", "Ultra++"][rawValue]
    }

    // Keep the shortcuts from 1.1 even when inserting stops in the slider.
    var key: String { ["0", "1", "p", "2", "3", "4", "5", "6"][rawValue] }
    var shortcut: String { "⌘" + key.uppercased() }
    var purpose: String {
        switch self {
        case .check: return "Find out why it won’t open"
        case .light: return "Clean up signing metadata"
        case .permissionsOnly: return "Make it executable"
        case .normal: return "Repair the signature"
        case .really: return "Fix signing and permissions"
        case .ultra: return "Check compatibility and repair"
        case .ultraPlus: return "Repair a trusted download"
        case .ultraPlusPlus: return "Repair and diagnose launch failures"
        }
    }
    var signs: Bool { self == .normal || resets }
    var clearsMetadata: Bool { self == .light || signs }
    var permissions: Bool { self == .permissionsOnly || resets }
    var resets: Bool { self == .really || isUltra }
    var isUltra: Bool { self == .ultra || reviewsDownload }
    var reviewsDownload: Bool { self == .ultraPlus || self == .ultraPlusPlus }

    var tip: String {
        switch self {
        case .check: return "Nothing changes and the selected file stays closed."
        case .light: return "Start here if signing fails after copying an app."
        case .permissionsOnly: return "Try this if Terminal says “permission denied”."
        case .normal: return "Valid signatures stay intact."
        case .really: return "You choose which resets to include."
        case .ultra: return "Try this if an app can’t find its own executable."
        case .ultraPlus: return "Only for downloads you trust. Check the path first."
        case .ultraPlusPlus: return "The report lists anything that still needs a fix."
        }
    }

    // These are also the actions shown in the confirmation sheet.
    func actions(bare: Bool, script: Bool, includeOptions: Bool = true) -> [String] {
        let canSign = !bare || !script
        if self == .check {
            var rows = [script ? "Check the script header and interpreter" : "Check the CPU and macOS version",
                        "Check execute permission and quarantine"]
            if canSign { rows.append("Verify the code signature") }
            if !script { rows.append("Trace required libraries and frameworks") }
            if !bare { rows.append("Check bundled helpers and framework links") }
            rows.append("Read the latest matching crash report")
            return rows
        }
        if self == .permissionsOnly {
            return [bare ? "Restore your permission to run this file" : "Restore execute permission on the app",
                    bare ? "Keep the file contents and metadata" : "Restore permission to run its helpers",
                    "Leave signatures and app data alone"]
        }
        var rows = ["Clear Finder info and resource forks"]
        if signs && canSign { rows.append("Sign unsigned code and fix ad hoc signatures") }
        if permissions { rows.append(bare ? "Restore your permission to run this file" : "Make the app and its helpers executable") }
        if self == .light { rows.append("Keep signatures, permissions and quarantine") }
        if self == .normal && !canSign { rows.append("Standalone scripts don’t need signing") }
        if isUltra {
            if script {
                rows.append("Check the interpreter and fix the first line")
            } else {
                rows.append("Check the CPU, macOS and required libraries")
            }
            if !bare { rows.append("Fix app entries and refresh Finder’s app list") }
        }
        if self == .ultraPlusPlus {
            if !bare { rows.append("Fix scripts and missing framework links") }
            rows.append(script ? "Remove stray header bytes and check crashes" : "Trace nested libraries and check crash reports")
        }
        if includeOptions && resets && !bare { rows.append("Optionally reset caches, saved state and privacy") }
        if includeOptions && reviewsDownload { rows.append("Clear quarantine only if Gatekeeper approves") }
        return rows
    }
}
