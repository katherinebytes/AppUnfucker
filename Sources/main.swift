import AppKit
import CoreServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    let panel = RepairView()
    let window = RepairWindow(contentRect: .init(origin:.zero, size:RepairView.size),
                              styleMask: [.borderless, .miniaturizable], backing:.buffered, defer:false)
    var target: Target?
    var mode = Level.recommended
    var busy = false
    var runItem: NSMenuItem?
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
        select(.recommended)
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
        runItem = file.items.last
        action(file, "Show Repairs in Finder", #selector(showRepairs), "r")
        file.addItem(.separator())
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = NSMenu(title:"Edit")
        add(edit)
        edit.addItem(withTitle:"Copy", action:#selector(NSText.copy(_:)), keyEquivalent:"c")
        edit.addItem(withTitle:"Select All", action:#selector(NSText.selectAll(_:)), keyEquivalent:"a")
        add(modes)
        for level in Level.allCases {
            let suffix = level == .recommended ? " (Recommended)" : ""
            action(modes, level.title + " — " + level.purpose + suffix, #selector(changeMode(_:)), level.key)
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
        runItem?.title = level == .check ? "Check Launch…" : "Unfuck…"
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
        guard let id = t.resetID, mode.resets else { return false }
        let paths = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
        return !paths.contains { link in
            let url = link.resolvingSymlinksInPath()
            return url.path != t.url.path && !url.path.contains("/Library/Application Support/App Unfucker/Repairs/")
              && FileManager.default.fileExists(atPath: url.path)
        }
    }

    @objc func review() {
        guard !busy, window.attachedSheet == nil else { return }
        guard let chosen = target else { chooseFile(reviewAfter:true); return }
        let t: Target
        do { t = try chosen.snapshotForReview() } catch { self.error(error.localizedDescription); return }
        target = t
        let plan = Repair(target:t, level:mode, resetState:false, resetPrivacy:false)
        if mode == .check { start(plan); return }
        if let id = t.id, !NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty {
            error("Quit \(t.url.lastPathComponent) first.")
            return
        }
        let alert = NSAlert()
        alert.messageText = "\(mode.title) — \(t.url.lastPathComponent)"
        let selected = mode
        let removing: Bool
        do { removing = try selected.reviewsDownload && DownloadMarker.present(on: t.url) }
        catch { self.error(error.localizedDescription); return }
        var notes = [t.url.path]
        if removing {
            alert.alertStyle = .warning
            notes.append("Only confirm if you trust this download. \(selected.title) clears quarantine on this item only after Gatekeeper approves the repaired copy. If approval fails, the original stays put and no resets run.")
        } else if selected.reviewsDownload {
            notes.append("This file has no quarantine marker. Only repair software you trust.")
        } else {
            notes.append("Only continue if you trust this file. Quarantine stays in place.")
        }
        let lines = selected.actions(bare: !t.bundle, script: t.script, includeOptions: false)
        notes.append(lines.map { "•  " + $0 }.joined(separator: "\n"))
        if mode.isUltra && !t.correctName { notes.append("Set the main executable to \(t.binary.lastPathComponent).") }
        notes.append(plan.archiveOriginal ? "The original goes in File → Show Repairs in Finder." : "The original will stay here. You’ll get a separate repaired copy.")
        let reset = plan.archiveOriginal && resetAllowed(t)
        let state = NSButton(checkboxWithTitle:"Move saved state and caches to the backup", target:nil, action:nil)
        let privacy = NSButton(checkboxWithTitle:"Reset privacy permissions (can’t be undone)", target:nil, action:nil)
        var options: NSStackView?
        if let id = t.resetID, reset {
            notes.append("These resets affect \(id) for your account.")
            let stack = NSStackView(views: [state, privacy])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 6
            state.state = .on
            privacy.state = .off
            stack.frame.size = stack.fittingSize
            options = stack
        } else if t.bundle && mode.resets {
            notes.append("Skipping resets. This needs a unique app ID and an in-place repair.")
        }
        alert.informativeText = notes.removeFirst()
        alert.accessoryView = reviewView(notes.joined(separator:"\n\n"), options: options)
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
        let checking = plan.level == .check
        progress.messageText = "\(checking ? "Checking" : "Repairing") \(plan.target.url.lastPathComponent)…"
        progress.informativeText = checking ? "Reading local launch requirements and crash reports. No files will change." :
            "Working on a copy. The original stays in place until the checks pass."
        let spinner = NSProgressIndicator(frame:.init(x:0,y:0,width:220,height:12))
        spinner.style = .bar
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)
        progress.accessoryView = spinner
        progress.addButton(withTitle:"Working…").isEnabled = false
        progress.beginSheetModal(for:window)
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try plan.run() }
            let failureNotes: LaunchNotes?
            if case .failure = result, plan.level == .ultraPlusPlus, (try? plan.target.recheck()) != nil {
                failureNotes = .inspect(plan.target, library: plan.library)
            } else { failureNotes = nil }
            DispatchQueue.main.async {
                self.window.endSheet(progress.window)
                self.busy = false
                switch result {
                case .failure(let failure):
                    if let notes = failureNotes {
                        self.showChecks(notes, title: "Repair stopped", message: failure.localizedDescription)
                    } else { self.error(failure.localizedDescription) }
                case .success(var report):
                    if checking, let notes = report.diagnostics {
                        self.showChecks(notes, title: "Launch check", message: "\(report.output.lastPathComponent) · No files changed")
                        return
                    }
                    if plan.level.isUltra, plan.target.bundle {
                        let code = LSRegisterURL(report.output as CFURL, true)
                        if code == noErr { report.changes.append("Refreshed Finder registration.") }
                        else { report.warnings.append("Finder registration failed (\(code)).") }
                    }
                    self.target = try? Target(report.output)
                    self.panel.heading.toolTip = report.output.path
                    self.done(report, level: plan.level)
                }
            }
        }
    }

    private func showChecks(_ notes: LaunchNotes, title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.accessoryView = reportView(reportText(notes: notes))
        alert.addButton(withTitle:"Done")
        alert.beginSheetModal(for:window)
    }

    func done(_ result: RepairReport, level: Level) {
        let alert = NSAlert()
        let clear = result.warnings.isEmpty && (result.diagnostics?.warnings.isEmpty ?? true)
        alert.messageText = clear ? "Repair complete" : "Repair finished with notes"
        alert.informativeText = result.inPlace ? "Original saved in Repairs." : "New copy in Repairs."
        alert.accessoryView = reportView(reportText(notes: result.diagnostics, changes: result.changes, warnings: result.warnings))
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
                    if let err {
                        DispatchQueue.main.async {
                            guard let self else { return }
                            let message = "\(err.localizedDescription) (\((err as NSError).domain) \(err._code))"
                            if level == .ultraPlusPlus, let notes = result.diagnostics {
                                self.showChecks(notes, title: "macOS couldn’t launch the app", message: message)
                            } else { self.error(message) }
                        }
                    }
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
