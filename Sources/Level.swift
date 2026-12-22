import Foundation

enum Level: Int, CaseIterable {
    case check, permissions, repair, ultra

    static let recommended = Level.repair

    var title: String {
        switch self {
        case .check: return "Check"
        case .permissions: return "Permissions"
        case .repair: return "Repair"
        case .ultra: return "Ultra"
        }
    }

    var key: String { String(rawValue) }
    var shortcut: String { "⌘" + key }
    var signs: Bool { self == .repair || self == .ultra }

    func purpose(bare: Bool, script: Bool) -> String {
        switch self {
        case .check: return "Diagnose launch problems"
        case .permissions: return "Restore execute permission"
        case .repair: return bare && script ? "Fix permissions and the script header" : "Fix permissions and signatures"
        case .ultra:
            if !bare { return "Repair the app and its embedded code" }
            return script ? "Repair the script and check its interpreter" : "Repair the file and trace its libraries"
        }
    }

    func tip(bare: Bool, downloaded: Bool = false) -> String {
        if downloaded && signs { return "Review quarantine removal for this download." }
        switch self {
        case .check: return "Select and copy details from the launch report."
        case .permissions: return "Use this for “permission denied” errors."
        case .repair: return bare ? "Review the file path before repair." : "Choose optional resets before repair."
        case .ultra: return "Review the launch report after repair."
        }
    }

    // Shared by the slider and the review sheet. Optional actions have their own controls.
    func actions(bare: Bool, script: Bool) -> [String] {
        let canSign = !bare || !script
        if self == .check {
            var rows = ["Check execute permission and quarantine"]
            if canSign { rows.append("Verify the code signature") }
            if script {
                rows.append("Check the script header and interpreter")
            } else {
                rows += ["Check CPU and macOS compatibility", "Trace required libraries and frameworks"]
            }
            if !bare { rows.append("Check helpers and framework links") }
            rows.append("Find the latest matching crash report")
            return rows
        }

        var rows = [bare ? "Make this file executable" : "Make the app and its helpers executable"]
        if self == .permissions { return rows }
        rows.append("Clear Finder info and resource forks")
        if canSign {
            rows.append("Sign unsigned code and fix ad hoc signatures")
            rows.append("Offer local signing for invalid developer signatures")
        }
        if script { rows.append("Fix the script’s interpreter line") }
        if self == .ultra {
            if !bare {
                rows += ["Fix app entries, helper scripts and framework links",
                         "Repair embedded code and register the app in Finder"]
            }
            if script {
                rows.append("Verify the interpreter and its command")
            } else {
                rows.append("Check CPU, macOS and library dependencies")
            }
            rows.append("Recheck the repair and look up crash reports")
        }
        return rows
    }
}
