import AppKit
import CoreServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    let panel = RepairView()
    let window = RepairWindow(contentRect: .init(origin:.zero, size:RepairView.size),
                              styleMask: [.borderless, .miniaturizable], backing:.buffered, defer:false)
    var target: Target?
    var mode = Level.really
    var busy = false
    let modes = NSMenu(title:"Mode")
    let repo = "https://github.com/katherinebytes/AppUnfucker"

    func applicationWillFinishLaunching(_ notification: Notification) {
        window.title = "App Unfucker"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.contentView = panel
        window.center()
        panel.pick.target = self
        panel.pick.action = #selector(choose)
        panel.repair.target = self
        panel.repair.action = #selector(review)
        panel.slider.change = { [weak self] in self?.select($0) }
        panel.handleFiles = { [weak self] in self?.receive($0) }
        makeMenu()
        select(.really)
        NSApp.servicesProvider = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSUpdateDynamicServices()
        present()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if busy { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    func present() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func makeMenu() {
        let bar = NSMenu()
        NSApp.mainMenu = bar
        func add(_ menu: NSMenu) {
            let item = NSMenuItem()
            bar.addItem(item)
            item.submenu = menu
        }
        func action(_ menu: NSMenu, _ title: String, _ selector: Selector, _ key: String = "") {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: key)
            item.target = self
        }
        let app = NSMenu(title: "App Unfucker")
        add(app)
        app.addItem(withTitle: "About App Unfucker", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        let services = NSMenu(title: "Services")
        let serviceItem = app.addItem(withTitle: "Services", action: nil, keyEquivalent: "")
        serviceItem.submenu = services
        NSApp.servicesMenu = services
        app.addItem(.separator())
        app.addItem(withTitle: "Hide App Unfucker", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit App Unfucker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = NSMenu(title: "File")
        add(file)
        action(file, "Open App or Executable…", #selector(choose), "o")
        action(file, "Unfuck…", #selector(review), "\r")
        action(file, "Show Repairs in Finder", #selector(showRepairs), "r")
        file.addItem(.separator())
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        add(modes)
        for level in Level.allCases {
            action(modes, level.title, #selector(changeMode(_:)), String(level.rawValue+1))
            modes.items.last?.tag = level.rawValue
        }
        let help = NSMenu(title: "Help")
        add(help)
        action(help, "Using App Unfucker", #selector(guide), "?")
        action(help, "Open Privacy & Security", #selector(privacy))
        action(help, "Original mockup by @bomberfish77", #selector(tweet))
    }
    @objc func guide() { NSWorkspace.shared.open(URL(string: repo + "#readme")!) }
    @objc func tweet() { NSWorkspace.shared.open(URL(string: "https://x.com/bomberfish77/status/2132007088952057995")!) }
    @objc func privacy() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!) }
    @objc func showRepairs() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/App Unfucker/Repairs")
        if FileManager.default.fileExists(atPath: dir.path) { NSWorkspace.shared.open(dir) }
        else { error("No repairs yet.") }
    }
    @objc func changeMode(_ sender: NSMenuItem) {
        if let level = Level(rawValue: sender.tag) { select(level) }
    }
    func select(_ level: Level) {
        guard !busy, window.attachedSheet == nil else { return }
        mode = level
        panel.update(mode, bare: target?.bundle == false, script: target?.script == true)
        for item in modes.items { item.state = item.tag == mode.rawValue ? .on : .off }
    }
    func application(_ sender: NSApplication, open urls: [URL]) { receive(urls) }

    @objc(openInAppUnfucker:userData:error:)
    func openInAppUnfucker(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = board.readObjects(forClasses:[NSURL.self], options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        if urls.isEmpty, let paths = board.propertyList(forType: .init("NSFilenamesPboardType")) as? [String] {
            receive(paths.map { URL(fileURLWithPath:$0) })
        } else { receive(urls) }
    }

    @discardableResult func receive(_ urls: [URL]) -> Bool {
        present()
        guard !busy, window.attachedSheet == nil else { NSSound.beep(); return false }
        guard urls.count == 1 else { error("Select one app or executable at a time."); return false }
        do {
            let t = try Target(urls[0])
            target = t
            window.title = "App Unfucker — " + t.url.lastPathComponent
            panel.heading.stringValue = window.title
            panel.heading.toolTip = t.url.path
            select(mode)
            return true
        } catch { self.error(error.localizedDescription); return false }
    }

    func error(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Couldn’t do that"
        alert.informativeText = message
        alert.beginSheetModal(for: window)
    }
    @objc func choose() { chooseFile(reviewAfter: false) }
    private func chooseFile(reviewAfter: Bool) {
        guard !busy, window.attachedSheet == nil else { return }
        let picker = NSOpenPanel()
        picker.message = "Choose a Mac app, an executable or a script."
        picker.canChooseDirectories = false
        picker.treatsFilePackagesAsDirectories = false
        picker.allowsMultipleSelection = false
        picker.resolvesAliases = false
        picker.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let self, let url = picker.url else { return }
            DispatchQueue.main.async {
                if self.receive([url]), reviewAfter { self.review() }
            }
        }
    }

    private func resetAllowed(_ t: Target) -> Bool {
        guard let id = t.resetID, mode.permissions else { return false }
        let paths = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
        return !paths.contains { link in
            let url = link.resolvingSymlinksInPath()
            return url.path != t.url.path && !url.path.contains("/Library/Application Support/App Unfucker/Repairs/")
              && FileManager.default.fileExists(atPath: url.path)
        }
    }

    @objc func review() {
        guard !busy, window.attachedSheet == nil else { return }
        guard let t = target else { chooseFile(reviewAfter:true); return }
        do { try t.recheck() } catch { self.error(error.localizedDescription); return }
        if let id = t.id, !NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty {
            error("Quit \(t.url.lastPathComponent) first.")
            return
        }
        let plan = Repair(target:t, level:mode, resetState:false, resetPrivacy:false)
        let alert = NSAlert()
        alert.messageText = "\(mode.title) — \(t.url.lastPathComponent)"
        let selected = mode
        let removing: Bool
        do { removing = try selected == .ultraPlus && DownloadMarker.present(on: t.url) }
        catch { self.error(error.localizedDescription); return }
        var notes = [t.url.path]
        if removing {
            alert.alertStyle = .warning
            notes.append("Only confirm if you trust this download. Ultra+ clears the selected item’s quarantine marker after Gatekeeper accepts the repaired copy. If the check fails, nothing changes.")
        } else if selected == .ultraPlus {
            notes.append("This item has no quarantine marker. Ultra+ will run the usual Ultra repairs.")
        } else {
            notes.append("Only continue if you trust this file. Quarantine stays in place.")
        }
        notes.append("Clear Finder info and resource forks.")
        if mode.signs && (t.bundle || !t.script) {
            notes.append("Sign unsigned code or fix an invalid ad hoc signature. Keep valid signatures.")
        }
        if mode.permissions { notes.append("Restore missing execute permissions.") }
        if mode.isUltra {
            notes.append(t.bundle ? "Check compatibility, repair embedded code and refresh Finder registration." : "Check compatibility and fix a broken script header if needed.")
            if !t.correctName { notes.append("Set the main executable to \(t.binary.lastPathComponent).") }
        }
        notes.append(plan.archiveOriginal ? "The original goes in File → Show Repairs in Finder." : "The original will stay here. You’ll get a separate repaired copy.")
        let reset = plan.archiveOriginal && resetAllowed(t)
        let state = NSButton(checkboxWithTitle:"Move saved state and caches to the backup", target:nil, action:nil)
        let privacy = NSButton(checkboxWithTitle:"Reset privacy permissions (can’t be undone)", target:nil, action:nil)
        if let id = t.resetID, reset {
            notes.append("These resets affect \(id) for your account.")
            let stack = NSStackView(views: [state, privacy])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 6
            state.state = .on
            privacy.state = .off
            stack.frame.size = stack.fittingSize
            alert.accessoryView = stack
        } else if t.bundle && mode.permissions {
            notes.append("Skipping resets. This needs a unique app ID and an in-place repair.")
        }
        alert.informativeText = notes.joined(separator:"\n\n")
        let confirm = alert.addButton(withTitle:removing ? "Repair & Remove Quarantine" : "Unfuck")
        let cancel = alert.addButton(withTitle:"Cancel")
        cancel.keyEquivalent = "\u{1b}"
        if removing {
            confirm.hasDestructiveAction = true
            confirm.keyEquivalent = ""
            alert.window.defaultButtonCell = cancel.cell as? NSButtonCell
        }
        alert.beginSheetModal(for: window) { [weak self] result in
            guard result == .alertFirstButtonReturn, let self else { return }
            let repair = Repair(target:t, level:selected, resetState:reset && state.state == .on,
                                resetPrivacy:reset && privacy.state == .on, confirmedQuarantineRemoval:removing)
            DispatchQueue.main.async { self.start(repair) }
        }
    }

    func start(_ plan: Repair) {
        busy = true
        let progress = NSAlert()
        progress.messageText = "Repairing \(plan.target.url.lastPathComponent)…"
        progress.informativeText = plan.confirmedQuarantineRemoval ?
            "Checking the repaired copy with Gatekeeper. Your original is still in place." : "Checking the staged copy."
        let spinner = NSProgressIndicator(frame:.init(x:0,y:0,width:220,height:12))
        spinner.style = .bar
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)
        progress.accessoryView = spinner
        progress.addButton(withTitle:"Working…").isEnabled = false
        progress.beginSheetModal(for:window)
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try plan.run() }
            DispatchQueue.main.async {
                self.window.endSheet(progress.window)
                self.busy = false
                switch result {
                case .failure(let failure): self.error(failure.localizedDescription)
                case .success(var report):
                    if plan.level.isUltra, plan.target.bundle {
                        let code = LSRegisterURL(report.output as CFURL, true)
                        if code == noErr { report.changes.append("Refreshed Finder registration.") }
                        else { report.warnings.append("Finder registration failed (\(code)).") }
                    }
                    self.target = try? Target(report.output)
                    self.panel.heading.toolTip = report.output.path
                    self.done(report)
                }
            }
        }
    }

    func done(_ result: RepairReport) {
        let alert = NSAlert()
        alert.messageText = result.warnings.isEmpty ? "Repair complete" : "Repair finished with notes"
        let summary = result.inPlace ? "Original saved in Repairs." : "New copy in Repairs."
        alert.informativeText = (result.changes + result.warnings + [summary]).joined(separator:"\n")
        alert.addButton(withTitle:"Done")
        alert.addButton(withTitle:"Show in Finder")
        alert.addButton(withTitle:result.inPlace ? "Show Backup" : "Show Repairs")
        let canLaunch = target?.bundle == true
        if canLaunch { alert.addButton(withTitle:"Launch App") }
        if result.quarantined { alert.addButton(withTitle:"Privacy & Security…") }
        alert.beginSheetModal(for:window) { [weak self] response in
            switch response {
            case .alertSecondButtonReturn: NSWorkspace.shared.activateFileViewerSelecting([result.output])
            case .alertThirdButtonReturn: NSWorkspace.shared.open(result.archive)
            case NSApplication.ModalResponse(rawValue: 1003) where canLaunch:
                NSWorkspace.shared.openApplication(at: result.output, configuration: .init()) { _, err in
                    if let err { DispatchQueue.main.async { self?.error(err.localizedDescription) } }
                }
            case NSApplication.ModalResponse(rawValue: 1003), NSApplication.ModalResponse(rawValue: 1004):
                self?.privacy()
            default: break
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
