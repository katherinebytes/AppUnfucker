import AppKit

func ink(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255)/255, green: CGFloat(hex >> 8 & 255)/255,
            blue: CGFloat(hex & 255)/255, alpha: 1)
}
func round(_ x: Int,_ y: Int,_ w: Int,_ h: Int,_ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x:x,y:y,width:w,height:h), xRadius:r, yRadius:r)
}
func draw(_ px: Int, _ name: String) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,
                                   samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                   bytesPerRow:0,bitsPerPixel:0)!
    let context = NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.current = context
    let scale = CGFloat(px)/1024
    context.cgContext.scaleBy(x:scale, y:scale)
    let body = round(100,100,824,824,186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width:0,height:-18*scale)
    shadow.shadowBlurRadius = 28*scale
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
    shadow.set()
    ink(0x142029).setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting:ink(0x162631),ending:ink(0x485961))!.draw(in:body,angle:90)
    ink(0x65747e).setStroke()
    body.lineWidth = 6
    body.stroke()
    ink(0x596971).setFill()
    NSRect(x:101,y:710,width:822,height:5).fill()
    for (i,color) in [0xff6856,0xffc531,0x62d83f].enumerated() {
        ink(color).setFill()
        round(203+i*118,767,83,83,42).fill()
    }
    ink(0x697985).setFill()
    round(186,393,652,62,31).fill()
    ink(0x238dff).setFill()
    round(186,393,482,62,31).fill()
    ink(0xeff9ff).setFill()
    round(588,342,167,164,83).fill()
    NSGraphicsContext.saveGraphicsState()
    context.cgContext.translateBy(x:490,y:432)
    context.cgContext.rotate(by:-CGFloat.pi/4)
    shadow.shadowOffset = NSSize(width:0,height:-12*scale)
    shadow.shadowBlurRadius = 16*scale
    shadow.set()
    let wrench = NSBezierPath()
    wrench.move(to:.init(x:-69,y:319))
    wrench.curve(to:.init(x:-76,y:60),controlPoint1:.init(x:-194,y:259),controlPoint2:.init(x:-188,y:121))
    wrench.line(to:.init(x:-65,y:-230))
    wrench.curve(to:.init(x:65,y:-230),controlPoint1:.init(x:-65,y:-320),controlPoint2:.init(x:65,y:-320))
    wrench.line(to:.init(x:76,y:60))
    wrench.curve(to:.init(x:69,y:319),controlPoint1:.init(x:188,y:121),controlPoint2:.init(x:194,y:259))
    wrench.line(to:.init(x:69,y:198))
    wrench.line(to:.init(x:0,y:156))
    wrench.line(to:.init(x:-69,y:198))
    wrench.close()
    wrench.appendOval(in:NSRect(x:-28,y:-256,width:56,height:56))
    wrench.windingRule = .evenOdd
    ink(0xf3f8fc).setFill()
    wrench.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.current = nil
    try bitmap.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath:CommandLine.arguments[1]+"/"+name+".png"))
}
for size in [16,32,128,256,512] {
    try draw(size, "icon_\(size)x\(size)")
    try draw(size*2, "icon_\(size)x\(size)@2x")
}
