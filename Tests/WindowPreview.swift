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
