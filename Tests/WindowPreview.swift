import AppKit

@main
struct Preview {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let panel = RepairView()
        let window = RepairWindow(contentRect: panel.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = panel
        window.backgroundColor = .clear
        window.isOpaque = false
        panel.slider.change = { [weak panel] in panel?.update($0) }
        precondition(panel.slider.current == .recommended)
        precondition(Level.recommended == .repair)
        precondition(Level.recommended.shortcut == "⌘2")
        precondition(abs(panel.recommendation.frame.midX - panel.slider.frame.minX - panel.slider.position(.recommended)) < 0.01)
        for level in Level.allCases {
            panel.stops[level.rawValue].performClick(nil)
            precondition(panel.slider.current == level)
            precondition(abs(panel.stops[level.rawValue].frame.midX - panel.slider.frame.minX - panel.slider.position(level)) < 0.01)
            precondition(panel.slider.level(at: panel.slider.position(level)) == level)
            let next = Level.allCases[min(level.rawValue + 1, Level.allCases.count - 1)]
            precondition(panel.slider.accessibilityPerformIncrement() && panel.slider.current == next)
            panel.update(level)
            let previous = Level.allCases[max(0, level.rawValue - 1)]
            precondition(panel.slider.accessibilityPerformDecrement() && panel.slider.current == previous)
            panel.update(level)
            panel.recommendation.performClick(nil)
            precondition(panel.slider.current == .recommended)
            for (bare, script) in [(true,true), (true,false), (false,true), (false,false)] {
                panel.update(level, bare: bare, script: script)
                precondition(panel.selection.stringValue == level.shortcut)
                precondition(panel.recommendation.frame.maxY < panel.purpose.frame.minY)
                precondition(panel.purpose.frame.maxX < panel.selection.frame.minX)
                let rows = panel.rows.filter { !$0.isHidden }
                precondition(rows.count == level.actions(bare:bare, script:script).count)
                precondition(rows.last!.frame.maxY < panel.pick.frame.minY)
                for stop in panel.stops { precondition(stop.attributedTitle.size().width < stop.frame.width) }
                let tip = level.tip(bare: bare)
                precondition(panel.tips.filter { !$0.isHidden }.map(\.stringValue).joined(separator:" ") == tip)
                precondition(rows.last!.frame.maxY < panel.tips.first { !$0.isHidden }!.frame.minY)
                for case let field as NSTextField in panel.subviews where !field.isHidden {
                    let width = field.stringValue.size(withAttributes:[.font:field.font!]).width
                    precondition(width <= field.frame.width - 4, "Clipped \(field.stringValue)")
                }
            }
            window.displayIfNeeded()
            let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(panel.bounds.width * 2),pixelsHigh:Int(panel.bounds.height * 2),
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                bytesPerRow:0,bitsPerPixel:0)!
            bitmap.size = panel.bounds.size
            panel.cacheDisplay(in:panel.bounds,to:bitmap)
            let bytes = bitmap.representation(using:.png,properties:[:])!
            try bytes.write(to: URL(fileURLWithPath:"build/mode-\(level.rawValue).png"))
            print("✓", level.title, panel.bounds.size)
        }
        panel.traffic[2].performClick(nil)
        precondition(abs(panel.frame.width - RepairView.size.width * 1.5) <= 1, "Zoomed panel \(panel.frame.size)")
        panel.recommendation.performClick(nil)
        precondition(panel.slider.current == .recommended)
        panel.update(.repair)
        precondition(abs(panel.bounds.width - RepairView.size.width) < 0.01 && abs(panel.bounds.height - RepairView.size.height) < 0.01, "Panel bounds \(panel.bounds.size)")
        panel.traffic[2].performClick(nil)
        precondition(panel.frame.size == RepairView.size)

        let actions = Level.ultra.actions(bare:false, script:false)
        let privacy = NSButton(checkboxWithTitle:"Reset privacy permissions (can’t be undone)", target:nil, action:nil)
        let state = NSButton(checkboxWithTitle:"Move saved state and caches to the backup", target:nil, action:nil)
        let quarantine = NSButton(checkboxWithTitle:"Remove quarantine after Gatekeeper approval", target:nil, action:nil)
        let options = NSStackView(views:[state, privacy, quarantine])
        options.orientation = .vertical
        options.alignment = .leading
        let review = reviewView(actions.joined(separator:"\n"), options:options)
        let alert = NSAlert()
        alert.accessoryView = review
        alert.addButton(withTitle:"Unfuck")
        alert.addButton(withTitle:"Cancel")
        alert.layout()
        review.layoutSubtreeIfNeeded()
        precondition(review.frame.width >= 389 && review.frame.height > 160, "Small review \(review.frame)")
        precondition(options.frame.height >= 30 && !options.frame.intersects(review.arrangedSubviews[0].frame))
        let scrolling = reportView(String(repeating:"Missing library\n", count:150))
        precondition(scrolling.frame.height <= 285 && scrolling.documentView!.frame.height > scrolling.frame.height)
        print("✓ Review, reset checkboxes and long reports", review.frame.size)
    }
}
