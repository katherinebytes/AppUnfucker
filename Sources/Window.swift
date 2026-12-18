import AppKit

extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255)/255, green: CGFloat(hex >> 8 & 255)/255,
                  blue: CGFloat(hex & 255)/255, alpha: 1)
    }
}

final class RepairWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func performClose(_ sender: Any?) { if attachedSheet == nil { close() } }
}

final class ActionButton: NSButton {
    var primary = false
    override func draw(_ rect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        NSGradient(starting: NSColor(hex: primary ? 0x0098ff : 0x48555a),
                   ending: NSColor(hex: primary ? 0x0078ee : 0x3b474c))?.draw(in: box, angle: isFlipped ? 90 : -90)
        if isHighlighted { NSColor.black.withAlphaComponent(0.2).setFill(); box.fill() }
        NSColor.white.withAlphaComponent(0.15).setStroke()
        box.lineWidth = 0.8
        box.stroke()
        let attrs: [NSAttributedString.Key:Any] = [.font: NSFont.systemFont(ofSize: 15.5, weight: .regular),
                                                  .foregroundColor: NSColor(hex: 0xf1f5f6)]
        let size = title.size(withAttributes: attrs)
        title.draw(at: NSPoint(x: (bounds.width-size.width)/2, y: (bounds.height-size.height)/2), withAttributes: attrs)
    }
}

final class Light: NSButton {
    let colorValue: Int
    let glyph: String
    var showSymbol = false { didSet { needsDisplay = true } }
    init(_ x: CGFloat, _ color: Int, _ symbol: String, _ name: String) {
        colorValue = color
        glyph = symbol
        super.init(frame: NSRect(x: x, y: 10.5, width: 16.5, height: 16.5))
        isBordered = false
        title = name
        setAccessibilityLabel(name)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.4, dy: 0.4))
        let color = NSColor(hex: colorValue)
        NSGradient(starting: color.highlight(withLevel: 0.18)!, ending: color)?.draw(in: shape, angle: 90)
        NSColor.white.withAlphaComponent(0.29).setStroke()
        shape.lineWidth = 0.6
        shape.stroke()
        if showSymbol || isHighlighted {
            let attr: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize: 12, weight: .bold),
                                                      .foregroundColor:NSColor.black.withAlphaComponent(0.65)]
            let size = glyph.size(withAttributes: attr)
            glyph.draw(at: .init(x: bounds.midX-size.width/2, y: bounds.midY-size.height/2), withAttributes: attr)
        }
    }
}

final class ModeSlider: NSSlider {
    var change: ((Level) -> Void)?
    var current: Level = .really {
        didSet {
            integerValue = current.rawValue
            setAccessibilityValueDescription(current.title)
            needsDisplay = true
        }
    }
    override var isFlipped: Bool { true }
    override func draw(_ rect: NSRect) {
        let x = 12 + CGFloat(min(current.rawValue, 2)) * (bounds.width-24) / 2
        let track = NSBezierPath(roundedRect: NSRect(x: 0, y: 10, width: bounds.width, height: 7), xRadius: 3.5, yRadius: 3.5)
        NSColor(hex: 0x525d62).setFill()
        track.fill()
        NSColor(hex: current == .ultraPlus ? 0x00c7bb : (current.isUltra ? 0xb966fa : 0x387cf1)).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 10, width: x, height: 7), xRadius: 3.5, yRadius: 3.5).fill()
        for tick in [12, bounds.midX, bounds.width - 12] {
            NSColor(hex: 0x536065).setFill()
            NSRect(x: tick-0.8, y: 20.5, width: 1.6, height: 2.2).fill()
        }
        NSColor(hex: 0xe0e3e4).setFill()
        NSBezierPath(roundedRect: NSRect(x: x-11.8, y: 4, width: 23.6, height: 19), xRadius: 10, yRadius: 10).fill()
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        mouseDragged(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        let i = max(0, min(2, Int(((x-12)/(bounds.width-24)*2).rounded())))
        if i == 2 && event.modifierFlags.contains(.option) {
            change?(event.modifierFlags.contains(.shift) ? .ultraPlus : .ultra)
        } else {
            change?(Level(rawValue: i)!)
        }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123, 125: accessibilityPerformDecrement()
        case 124, 126: accessibilityPerformIncrement()
        default: super.keyDown(with: event)
        }
    }
    @discardableResult override func accessibilityPerformIncrement() -> Bool {
        change?(Level(rawValue: min(Level.allCases.count-1,current.rawValue+1))!)
        return true
    }
    @discardableResult override func accessibilityPerformDecrement() -> Bool {
        change?(Level(rawValue: max(0,current.rawValue-1))!)
        return true
    }
    override func setAccessibilityValue(_ value: Any?) {
        if let i = value as? Int, let mode = Level(rawValue: i) { change?(mode) }
    }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
}

final class RepairView: NSView {
    static let size = NSSize(width: 399, height: 273)
    let slider = ModeSlider(frame: .init(x: 18.5, y: 52.5, width: 362, height: 25))
    let pick = ActionButton(frame: .init(x: 191.5, y: 225.5, width: 100.5, height: 28.5))
    let repair = ActionButton(frame: .init(x: 301, y: 225.5, width: 79.5, height: 28.5))
    let traffic = [Light(10.5, 0xf56352, "×", "Close"), Light(37.5, 0xffbf1b, "−", "Minimise"), Light(64.5, 0x51c50c, "+", "Zoom")]
    var handleFiles: (([URL]) -> Void)?
    var heading = NSTextField()
    var rows = [NSTextField]()
    var modeLabels = [NSButton]()
    var dropHover = false { didSet { needsDisplay = true } }
    private var extra = NSTextField()
    private var mode: Level = .really

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    init() {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        appearance = NSAppearance(named: .darkAqua)
        registerForDraggedTypes([.fileURL])
        for (index, button) in traffic.enumerated() {
            button.tag = index
            button.target = self
            button.action = #selector(windowAction(_:))
            addSubview(button)
        }
        addTrackingArea(NSTrackingArea(rect: .init(x: 7, y: 7, width: 80, height: 27),
                                       options: [.activeAlways, .mouseEnteredAndExited], owner: self))
        heading = label("App Unfucker", 99, 9, 291, 15.5, 0xa3adaf, .semibold)
        heading.lineBreakMode = .byTruncatingMiddle
        slider.minValue = 0
        slider.maxValue = Double(Level.allCases.count - 1)
        slider.setAccessibilityLabel("Repair level")
        slider.toolTip = "⌘4 for Ultra, ⌘5 for Ultra+. You can also click the rightmost label to cycle."
        addSubview(slider)
        for (i, title) in Level.allCases.prefix(3).map({$0.title}).enumerated() {
            let button = NSButton(frame: .init(x: 18.5 + CGFloat(i)*120.5, y: 77, width: 121, height: 16))
            button.isBordered = false
            button.tag = i
            button.title = title
            button.font = .systemFont(ofSize: 12, weight: .regular)
            button.alignment = [.left, .center, .right][i]
            button.contentTintColor = NSColor(hex: 0xe0e6e7)
            button.target = self
            button.action = #selector(labelClicked(_:))
            if i == 2 { button.toolTip = "Click again for Ultra (⌘4)" }
            modeLabels.append(button)
            addSubview(button)
        }
        _ = label("This will:", 18.5, 98.5, 340, 15.5, 0xe4eaec)
        let lines = ["- Clear the extended attributes", "- Resign ad-hoc", "- Restore binary executable permissions",
                     "- Reset saved state, caches & TCC permissions"]
        for i in 0..<lines.count {
            rows.append(label(lines[i], 18.5, 118.5 + CGFloat(i)*18.5, 373, 14.35, 0xffffff, .regular))
        }
        rows[3].toolTip = "Review the app ID and choose which resets to allow before making changes."
        extra = label("- Check the build & repair bundled helpers", 18.5, 191.5, 374, 13.8, 0xd695ff, .regular)
        for (i, line) in ["Pro tip: Start low, and", "ratchet it up as you get", "more frustrated"].enumerated() {
            _ = label(line, 18.5, 208 + CGFloat(i)*15.5, 172, 12.1, 0x9da7aa, .medium)
        }
        pick.title = "Open App"
        repair.title = "Unfuck"
        repair.primary = true
        for button in [pick, repair] {
            button.isBordered = false
            button.setAccessibilityLabel(button.title)
            addSubview(button)
        }
        pick.toolTip = "Choose an application or executable (⌘O)"
        repair.toolTip = "Review the changes first (⌘Return)"
        update(.really)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat,
                       _ color: Int, _ weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = NSColor(hex: color)
        label.frame = NSRect(x: x-2, y: y, width: width, height: ceil(size*1.35))
        label.maximumNumberOfLines = 1
        addSubview(label)
        return label
    }
    func update(_ level: Level, bare: Bool = false, script: Bool = false) {
        mode = level
        slider.current = level
        let plus = level == .ultraPlus
        modeLabels[2].title = level.isUltra ? level.title.uppercased() : Level.really.title
        modeLabels[2].contentTintColor = NSColor(hex: plus ? 0x4be3d3 : (level.isUltra ? 0xd695ff : 0xe0e6e7))
        rows[0].stringValue = plus ? "- Remove quarantine if Gatekeeper approves" : "- Clear the extended attributes"
        rows[0].toolTip = plus ? "Only the selected item, after confirmation and a successful macOS assessment." :
            "Clear Finder info and resource forks that block signing. Keep quarantine and provenance."
        let signs = level.signs && (!bare || !script)
        rows[1].stringValue = plus ? (signs ? "- Clear Finder info & forks, sign if needed" : "- Clear Finder info & resource forks") : "- Resign ad-hoc"
        rows[1].toolTip = signs ? "Sign unsigned code or repair broken ad hoc signatures. Preserve valid signatures." :
            "Clear Finder info and resource forks that can block signing."
        let colors = [plus ? 0x4be3d3 : 0xfaff64, 0xf89d4d, 0xdb4038, 0xdb4038]
        let active = [true, signs || plus, level.permissions, level.permissions && !bare]
        var next: CGFloat = 118.5
        for (index, row) in rows.enumerated() {
            row.isHidden = !active[index]
            row.textColor = NSColor(hex: colors[index])
            row.frame.origin.y = next
            if active[index] { next += 18.5 }
        }
        extra.isHidden = !level.isUltra
        extra.stringValue = script && bare ? "- Check the interpreter & fix the header" :
            (bare ? "- Check architecture, macOS & libraries" : "- Check the build & repair bundled helpers")
        extra.frame.origin.y = next - 1
        switch level {
        case .ultraPlus: modeLabels[2].toolTip = "Click for REALLY Fucked (⌘3)"
        case .ultra: modeLabels[2].toolTip = "Click for Ultra+ (⌘5)"
        default: modeLabels[2].toolTip = "Click again for Ultra (⌘4)"
        }
    }
    @objc private func labelClicked(_ sender: NSButton) {
        if sender.tag == 2 && (mode == .really || mode == .ultra) {
            slider.change?(mode == .really ? .ultra : .ultraPlus)
        } else {
            slider.change?(Level(rawValue: sender.tag)!)
        }
    }
    @objc private func windowAction(_ sender: NSButton) {
        guard let window, window.attachedSheet == nil else { return }
        switch sender.tag {
        case 0: window.close()
        case 1: window.miniaturize(nil)
        default:
            let factor: CGFloat = window.frame.width > Self.size.width ? 1 : 1.5
            let w = Self.size.width*factor, h = Self.size.height*factor
            window.setFrame(.init(x: window.frame.midX-w/2, y: window.frame.midY-h/2, width:w, height:h), display:true)
            bounds = .init(origin:.zero,size:Self.size)
            needsDisplay = true
        }
    }

    override func mouseEntered(with event: NSEvent) { traffic.forEach { $0.showSymbol = true } }
    override func mouseExited(with event: NSEvent) { traffic.forEach { $0.showSymbol = false } }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds, xRadius: 4.5, yRadius: 4.5)
        NSColor(hex: 0x222b30).setFill()
        box.fill()
        NSColor(hex: 0x3b4548).setFill()
        NSRect(x: 0, y: 36.5, width: 399, height: 1).fill()
        if dropHover {
            NSColor.controlAccentColor.setStroke()
            box.lineWidth = 4
            box.stroke()
        }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropHover = window?.attachedSheet == nil
        return dropHover ? .copy : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropHover = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHover = false
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly:true]) as? [URL] else { return false }
        handleFiles?(urls)
        return true
    }
}
