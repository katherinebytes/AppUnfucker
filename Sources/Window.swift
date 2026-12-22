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
    static let last = Level.allCases.count - 1
    var change: ((Level) -> Void)?
    var current: Level = .recommended {
        didSet {
            integerValue = current.rawValue
            setAccessibilityValueDescription(current.title + (current == .recommended ? ", recommended" : ""))
            needsDisplay = true
        }
    }
    override var isFlipped: Bool { true }
    private let inset: CGFloat = 22
    func position(_ level: Level) -> CGFloat {
        inset + CGFloat(level.rawValue) * (bounds.width - 2 * inset) / CGFloat(Self.last)
    }
    func level(at x: CGFloat) -> Level {
        let index = Int(((x - inset) * CGFloat(Self.last) / (bounds.width - 2 * inset)).rounded())
        return Level(rawValue: max(0, min(Self.last, index)))!
    }
    override func draw(_ rect: NSRect) {
        let x = position(current)
        let track = NSBezierPath(roundedRect: NSRect(x: 0, y: 10, width: bounds.width, height: 7), xRadius: 3.5, yRadius: 3.5)
        NSColor(hex: 0x525d62).setFill()
        track.fill()
        let colour = current == .ultra ? 0xb966fa : 0x387cf1
        NSColor(hex: colour).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 10, width: x, height: 7), xRadius: 3.5, yRadius: 3.5).fill()
        for item in Level.allCases {
            let tick = position(item)
            let standard = item == .recommended
            let radius: CGFloat = 2.5
            (standard ? Recommendation.tint : NSColor.white.withAlphaComponent(0.64)).setFill()
            NSBezierPath(ovalIn: .init(x: tick-radius, y: 13.5-radius, width: radius*2, height: radius*2)).fill()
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
        change?(level(at: x))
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

final class Recommendation: NSButton {
    static let tint = NSColor(hex: 0x89dfc2)
    override var isFlipped: Bool { true }
    override func draw(_ rect: NSRect) {
        let colour = isHighlighted ? NSColor.white : Self.tint
        let pointer = NSBezierPath()
        pointer.move(to: .init(x: bounds.midX, y: 0.5))
        pointer.line(to: .init(x: bounds.midX - 4, y: 5))
        pointer.line(to: .init(x: bounds.midX + 4, y: 5))
        pointer.close()
        colour.setFill()
        pointer.fill()
        let attrs: [NSAttributedString.Key:Any] = [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                                                  .foregroundColor: colour]
        let width = title.size(withAttributes: attrs).width
        title.draw(at: .init(x: bounds.midX - width / 2, y: 5.5), withAttributes: attrs)
    }
}

final class RepairView: NSView {
    static let size = NSSize(width: 399, height: 290)
    let slider = ModeSlider(frame: .init(x: 18.5, y: 69.5, width: 362, height: 25))
    let pick = ActionButton(frame: .init(x: 191.5, y: 242.5, width: 100.5, height: 28.5))
    let repair = ActionButton(frame: .init(x: 301, y: 242.5, width: 79.5, height: 28.5))
    let traffic = [Light(10.5, 0xf56352, "×", "Close"), Light(37.5, 0xffbf1b, "−", "Minimise"), Light(64.5, 0x51c50c, "+", "Zoom")]
    var handleFiles: (([URL]) -> Void)?
    var heading = NSTextField()
    var rows = [NSTextField]()
    private(set) var stops = [NSButton]()
    let recommendation = Recommendation()
    var tips = [NSTextField]()
    private(set) var purpose = NSTextField()
    private(set) var selection = NSTextField()
    private var zoom: CGFloat = 1
    private var panelSize = RepairView.size
    var dropHover = false { didSet { needsDisplay = true } }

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
        slider.toolTip = "Click a level, drag the slider or use the arrow keys."
        addSubview(slider)
        for level in Level.allCases {
            let stop = NSButton(title: level.title, target: self, action: #selector(selectStop(_:)))
            stop.tag = level.rawValue
            stop.isBordered = false
            let centre = slider.frame.minX + slider.position(level)
            let width = min(96, 2 * min(centre, bounds.width - centre))
            stop.frame = NSRect(x: centre - width / 2, y: 46, width: width, height: 23)
            stops.append(stop)
            addSubview(stop)
        }
        let standard = Level.recommended
        let centre = slider.frame.minX + slider.position(standard)
        recommendation.frame = NSRect(x: centre - 52, y: slider.frame.maxY, width: 104, height: 22)
        recommendation.isBordered = false
        recommendation.title = "Recommended"
        recommendation.setAccessibilityLabel("Select recommended level, \(standard.title)")
        recommendation.target = self
        recommendation.action = #selector(selectRecommended)
        addSubview(recommendation)
        purpose = label("", 18.5, 120, 318, 15.5, 0xe4eaec, .semibold)
        selection = label("", 260, 122.5, 124, 12.5, 0xb6c4c8, .medium)
        selection.alignment = .right
        for i in 0..<9 {
            rows.append(label("", 18.5, 143 + CGFloat(i)*18.5, 366, 13.75, 0xffffff))
        }
        for i in 0..<3 {
            tips.append(label("", 18.5, 226 + CGFloat(i)*15.5, 172, 12.1, 0xafbbbe, .medium))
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
        update(.recommended)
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
    func update(_ level: Level, bare: Bool = false, script: Bool = false, downloaded: Bool = false) {
        slider.current = level
        for (choice, stop) in zip(Level.allCases, stops) {
            let selected = choice == level
            let colour = selected ? 0xffffff : 0xaab8bc
            stop.attributedTitle = NSAttributedString(string: choice.title, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: selected ? .bold : .medium),
                .foregroundColor: NSColor(hex: colour)
            ])
            let description = choice.purpose(bare: bare, script: script)
            stop.toolTip = "\(description) (\(choice.shortcut))"
            stop.setAccessibilityLabel(choice.title + ", " + description)
            if choice == .recommended { recommendation.toolTip = stop.toolTip }
        }
        purpose.stringValue = level.purpose(bare: bare, script: script)
        selection.stringValue = level.shortcut
        selection.sizeToFit()
        selection.frame.origin.x = slider.frame.maxX + 2 - selection.frame.width
        purpose.frame.size.width = selection.frame.minX - purpose.frame.minX - 6
        let actions = level.actions(bare: bare, script: script)
        let colours = [0xfaff78, 0xffae66, 0xff8177, 0xff8177, 0xd6a6ff, 0xd6a6ff, 0x62ddce, 0x62ddce, 0xff8c9c]
        for (index, row) in rows.enumerated() {
            row.isHidden = index >= actions.count
            guard !row.isHidden else { continue }
            row.stringValue = "–  " + actions[index]
            row.textColor = NSColor(hex: level == .check ? 0x9fcdff : colours[index])
        }
        let extra = CGFloat(actions.count - 4) * 18.5
        panelSize.height = Self.size.height + extra
        let tip = level.tip(bare: bare, downloaded: downloaded)
        var words = tip.split(separator: " ")[...]
        var lines = [String]()
        let font = tips[0].font!
        while !words.isEmpty {
            var phrase = String(words.removeFirst())
            while let word = words.first {
                let next = phrase + " " + word
                guard next.size(withAttributes: [.font:font]).width <= 165 else { break }
                phrase = next
                words.removeFirst()
            }
            lines.append(phrase)
        }
        for (i, line) in tips.enumerated() {
            line.isHidden = i >= lines.count
            if !line.isHidden {
                line.stringValue = lines[i]
                line.frame.origin.y = 225 + extra + CGFloat(3 - lines.count + i) * 15.5
            }
        }
        repair.title = level == .check ? "Check" : "Unfuck"
        repair.setAccessibilityLabel(repair.title)
        repair.toolTip = level == .check ? "Run launch checks (⌘Return)" : "Review the changes first (⌘Return)"
        for button in [pick, repair] { button.frame.origin.y = 242.5 + extra }
        resizePanel()
    }
    private func resizePanel() {
        let size = NSSize(width: panelSize.width * zoom, height: panelSize.height * zoom)
        if let window, window.frame.size != size {
            let old = window.frame
            let frame = NSRect(x: old.midX - size.width / 2, y: old.maxY - size.height, width: size.width, height: size.height)
            window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: false)
        } else if window == nil { setFrameSize(size) }
        bounds = .init(origin: .zero, size: panelSize)
        needsDisplay = true
    }
    @objc private func selectStop(_ sender: NSButton) {
        if let level = Level(rawValue: sender.tag) { slider.change?(level) }
    }
    @objc private func selectRecommended() { slider.change?(.recommended) }
    @objc private func windowAction(_ sender: NSButton) {
        guard let window, window.attachedSheet == nil else { return }
        switch sender.tag {
        case 0: window.close()
        case 1: window.miniaturize(nil)
        default:
            zoom = zoom == 1 ? 1.5 : 1
            resizePanel()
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
