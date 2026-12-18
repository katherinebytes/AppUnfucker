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
        for expected in [Level.ultra, .ultraPlus, .really] {
            panel.modeLabels[2].performClick(nil)
            precondition(panel.slider.current == expected)
        }
        panel.update(.ultra)
        precondition(panel.slider.accessibilityPerformIncrement() && panel.slider.current == .ultraPlus)
        precondition(panel.slider.accessibilityPerformIncrement() && panel.slider.current == .ultraPlus)
        precondition(panel.slider.accessibilityPerformDecrement() && panel.slider.current == .ultra)
        for level in Level.allCases {
            panel.update(level)
            window.displayIfNeeded()
            let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:798,pixelsHigh:546,
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                bytesPerRow:0,bitsPerPixel:0)!
            bitmap.size = panel.bounds.size
            panel.cacheDisplay(in:panel.bounds,to:bitmap)
            let bytes = bitmap.representation(using:.png,properties:[:])!
            try bytes.write(to: URL(fileURLWithPath:"build/mode-\(level.rawValue).png"))
        }
    }
}
