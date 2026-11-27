// Draws the OpenClipboard icon into icon/logo-1024.png: three copies fanned out like the strip,
// one text, one colour, one image (what it remembers). No letters, so it reads at 16 px.
// Run icon/make-icon.sh (from anywhere), which also writes Resources/AppIcon.icns.
// ./gc build does not run this; the generated files are kept in the repo.
import AppKit

let size: CGFloat = 1024

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// One card: white body, coloured header, optional content drawn inside.
func drawCard(center: CGPoint, angle: CGFloat, header: NSColor, bodyAlpha: CGFloat, content: (NSRect) -> Void) {
    let w: CGFloat = 360, h: CGFloat = 450, headerH: CGFloat = 104, radius: CGFloat = 44
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: center.x, yBy: center.y)
    t.rotate(byDegrees: angle)
    t.concat()
    let rect = NSRect(x: -w / 2, y: -h / 2, width: w, height: h)

    let shadow = NSShadow()
    shadow.shadowColor = rgb(0x000000, 0.35)
    shadow.shadowBlurRadius = 30
    shadow.shadowOffset = NSSize(width: 0, height: -14)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    rgb(0xFFFFFF, bodyAlpha).setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()

    let card = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGraphicsContext.saveGraphicsState()
    card.addClip()
    header.setFill()
    NSRect(x: rect.minX, y: rect.maxY - headerH, width: w, height: headerH).fill()
    NSGraphicsContext.restoreGraphicsState()

    content(NSRect(x: rect.minX, y: rect.minY, width: w, height: h - headerH))
    NSGraphicsContext.restoreGraphicsState()
}

/// Grey bars standing in for lines of copied text.
func textLines(in area: NSRect, widths: [CGFloat]) {
    rgb(0x1E1B4B, 0.16).setFill()
    var y = area.maxY - 62
    for fraction in widths {
        NSBezierPath(roundedRect: NSRect(x: area.minX + 40, y: y, width: (area.width - 80) * fraction, height: 22),
                     xRadius: 11, yRadius: 11).fill()
        y -= 46
    }
}

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

// The tile: macOS icon grid (824 pt body on a 1024 canvas), deep indigo gradient.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
let tileShadow = NSShadow()
tileShadow.shadowColor = rgb(0x000000, 0.3)
tileShadow.shadowBlurRadius = 24
tileShadow.shadowOffset = NSSize(width: 0, height: -10)
NSGraphicsContext.saveGraphicsState()
tileShadow.set()
rgb(0x1E1B4B).setFill()
tilePath.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(colors: [rgb(0x312E81), rgb(0x4338CA), rgb(0x6D28D9)])!.draw(in: tilePath, angle: -50)

// Three cards fanned out, like the strip.
NSGraphicsContext.saveGraphicsState()
tilePath.addClip()
drawCard(center: CGPoint(x: 352, y: 500), angle: 12, header: rgb(0x4A73EE), bodyAlpha: 0.92) {
    textLines(in: $0, widths: [0.8, 0.95, 0.6, 0.85])
}
drawCard(center: CGPoint(x: 672, y: 500), angle: -12, header: rgb(0x21A066), bodyAlpha: 0.92) { area in
    // A copied colour: one swatch.
    rgb(0xF59E0B).setFill()
    NSBezierPath(roundedRect: area.insetBy(dx: 44, dy: 44).offsetBy(dx: 0, dy: 6), xRadius: 28, yRadius: 28).fill()
}
drawCard(center: CGPoint(x: 512, y: 470), angle: 0, header: rgb(0x8B5CF6), bodyAlpha: 1) { area in
    // A copied image: sun and two hills, clipped to a rounded frame.
    let frame = area.insetBy(dx: 40, dy: 40)
    let framePath = NSBezierPath(roundedRect: frame, xRadius: 30, yRadius: 30)
    NSGraphicsContext.saveGraphicsState()
    framePath.addClip()
    rgb(0xDBEAFE).setFill()
    frame.fill()
    rgb(0xFBBF24).setFill()
    NSBezierPath(ovalIn: NSRect(x: frame.maxX - 112, y: frame.maxY - 112, width: 72, height: 72)).fill()
    let back = NSBezierPath()
    back.move(to: CGPoint(x: frame.minX - 20, y: frame.minY))
    back.line(to: CGPoint(x: frame.minX + frame.width * 0.62, y: frame.minY + frame.height * 0.62))
    back.line(to: CGPoint(x: frame.maxX + 40, y: frame.minY))
    back.close()
    rgb(0x6366F1).setFill()
    back.fill()
    let front = NSBezierPath()
    front.move(to: CGPoint(x: frame.minX - 40, y: frame.minY))
    front.line(to: CGPoint(x: frame.minX + frame.width * 0.28, y: frame.minY + frame.height * 0.42))
    front.line(to: CGPoint(x: frame.minX + frame.width * 0.70, y: frame.minY))
    front.close()
    rgb(0x312E81).setFill()
    front.fill()
    NSGraphicsContext.restoreGraphicsState()
}
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: "icon/logo-1024.png"))
print("wrote icon/logo-1024.png")
