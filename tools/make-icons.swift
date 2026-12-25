// Draws the icons of the launch apps: apps/<slug>/icon/logo-1024.png and Resources/AppIcon.icns.
// Run it from the repo's folder, for all of them or by name: swift tools/make-icons.swift [slug…]
// Same shape and shadow as apps/openclipboard/icon/make-icon.swift.
import AppKit

typealias RGB = (CGFloat, CGFloat, CGFloat)
func color(_ c: RGB, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: a) }
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r) }
func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
func fill(_ p: NSBezierPath, _ c: NSColor = .white) { c.setFill(); p.fill() }
func line(_ points: [CGPoint], _ width: CGFloat, _ c: NSColor = .white) {
    let p = NSBezierPath()
    p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round
    p.move(to: points[0]); points.dropFirst().forEach { p.line(to: $0) }
    c.setStroke(); p.stroke()
}
func arc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat, _ width: CGFloat, _ c: NSColor = .white, clockwise: Bool = false, round: Bool = true) {
    let p = NSBezierPath()
    p.lineWidth = width; p.lineCapStyle = round ? .round : .butt
    p.appendArc(withCenter: CGPoint(x: x, y: y), radius: r, startAngle: from, endAngle: to, clockwise: clockwise)
    c.setStroke(); p.stroke()
}
func shadowed(_ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowColor = NSColor(white: 0, alpha: 0.22); s.shadowBlurRadius = 30; s.shadowOffset = CGSize(width: 0, height: -12)
    s.set(); draw()
    NSGraphicsContext.restoreGraphicsState()
}

struct Icon { let from: RGB, to: RGB, draw: () -> Void }

let icons: [String: Icon] = [
    "eject-it": Icon(from: (88, 160, 255), to: (28, 84, 214)) {
        let p = NSBezierPath()   // the eject sign: a triangle over a bar
        p.move(to: CGPoint(x: 512, y: 728)); p.line(to: CGPoint(x: 728, y: 476)); p.line(to: CGPoint(x: 296, y: 476)); p.close()
        p.lineJoinStyle = .round; p.lineWidth = 56
        shadowed { NSColor.white.set(); p.stroke(); fill(box(268, 292, 488, 92, 46)) }
        fill(p)
    },
    "pagepile": Icon(from: (255, 146, 104), to: (226, 62, 74)) {
        func page(_ x: CGFloat, _ y: CGFloat, _ turn: CGFloat, _ a: CGFloat) {
            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform(); t.translateX(by: x, yBy: y); t.rotate(byDegrees: turn); t.concat()
            shadowed { fill(box(-155, -205, 310, 410, 34), NSColor(white: 1, alpha: a)) }
            NSGraphicsContext.restoreGraphicsState()
        }
        page(448, 540, 14, 0.55); page(482, 522, 7, 0.78); page(530, 500, 0, 1)
        let ink = color((226, 62, 74), 0.85)
        for (i, w) in [CGFloat(190), 190, 120].enumerated() { fill(box(435, 590 - CGFloat(i) * 74, w, 30, 15), ink) }
    },
    "whatsbusy": Icon(from: (255, 190, 70), to: (240, 98, 34)) {
        shadowed { arc(512, 452, 236, 200, -20, 74, NSColor(white: 1, alpha: 0.45), clockwise: true) }
        shadowed { arc(512, 452, 236, 200, 48, 74, clockwise: true); line([CGPoint(x: 512, y: 452), CGPoint(x: 620, y: 572)], 52); fill(dot(512, 452, 62)) }
    },
    "portlist": Icon(from: (72, 206, 148), to: (12, 130, 110)) {
        let ink = color((12, 130, 110))
        for (i, on) in [true, true, false].enumerated() {
            let y = 634 - CGFloat(i) * 158
            shadowed { fill(box(262, y, 500, 122, 40), NSColor(white: 1, alpha: on ? 1 : 0.55)) }
            fill(dot(330, y + 61, 24), ink.withAlphaComponent(on ? 1 : 0.55))
            fill(box(392, y + 45, [CGFloat(250), 180, 220][i], 32, 16), ink.withAlphaComponent(on ? 0.45 : 0.3))
        }
    },
    "hiddenswitches": Icon(from: (110, 152, 184), to: (38, 66, 98)) {
        shadowed { fill(box(262, 540, 500, 212, 106)) }
        fill(dot(656, 646, 78), color((38, 66, 98)))
        shadowed { fill(box(262, 276, 500, 212, 106), NSColor(white: 1, alpha: 0.38)) }
        fill(dot(368, 382, 78))
    },
    "keepmic": Icon(from: (170, 132, 255), to: (88, 54, 204)) {
        shadowed { fill(box(414, 440, 196, 336, 98)) }
        shadowed { arc(512, 540, 184, 180, 360, 50); line([CGPoint(x: 512, y: 350), CGPoint(x: 512, y: 282)], 50); line([CGPoint(x: 420, y: 274), CGPoint(x: 604, y: 274)], 50) }
    },
    "diffdrop": Icon(from: (255, 122, 138), to: (38, 160, 112)) {
        shadowed { fill(box(236, 290, 258, 444, 40)); fill(box(530, 290, 258, 444, 40)) }
        let red = color((222, 58, 84)), green = color((22, 138, 92)), gray = color((120, 120, 130), 0.35)
        for y in [CGFloat(638), 388] { fill(box(280, y, 170, 34, 17), gray); fill(box(574, y, 170, 34, 17), gray) }
        fill(box(296, 494, 138, 38, 19), red)
        fill(box(590, 494, 138, 38, 19), green); fill(box(640, 444, 38, 138, 19), green)
    },
    "nextpic": Icon(from: (255, 170, 118), to: (128, 70, 190)) {
        let frame = box(226, 316, 500, 392, 54)
        shadowed { fill(frame) }
        NSGraphicsContext.saveGraphicsState()
        box(258, 348, 436, 328, 30).addClip()
        NSGradient(colors: [color((255, 206, 150)), color((214, 120, 170))])!.draw(in: CGRect(x: 258, y: 348, width: 436, height: 328), angle: 90)
        fill(dot(396, 588, 44))
        let hill = NSBezierPath()
        hill.move(to: CGPoint(x: 230, y: 330)); hill.line(to: CGPoint(x: 400, y: 500)); hill.line(to: CGPoint(x: 480, y: 430)); hill.line(to: CGPoint(x: 590, y: 560)); hill.line(to: CGPoint(x: 760, y: 340)); hill.close()
        fill(hill, color((92, 48, 140)))
        NSGraphicsContext.restoreGraphicsState()
        shadowed { fill(dot(724, 400, 118)) }
        line([CGPoint(x: 700, y: 456), CGPoint(x: 756, y: 400), CGPoint(x: 700, y: 344)], 40, color((112, 60, 176)))
    },
    "cleanzip": Icon(from: (255, 208, 92), to: (216, 140, 26)) {
        shadowed { fill(box(300, 256, 424, 512, 60)) }
        let ink = color((206, 126, 18))
        for i in 0..<5 { fill(box(i % 2 == 0 ? 458 : 516, 710 - CGFloat(i) * 50, 54, 34, 10), ink) }
        fill(box(456, 330, 112, 158, 36), ink)
        fill(box(488, 362, 48, 62, 20))
    },
    "spaceback": Icon(from: (92, 214, 206), to: (14, 104, 140)) {
        shadowed { arc(500, 500, 178, 78, 372, 124, round: false) }
        shadowed { arc(548, 552, 178, 24, 66, 124, NSColor(white: 1, alpha: 0.6), round: false) }
    },
]

func render(_ icon: Icon) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let tile = box(100, 100, 824, 824, 186)
    shadowed { fill(tile, color(icon.to)) }
    NSGradient(colors: [color(icon.from), color(icon.to)])!.draw(in: tile, angle: -60)
    icon.draw()
    NSGraphicsContext.current = nil
    return rep
}

let wanted = CommandLine.arguments.count > 1 ? Array(CommandLine.arguments.dropFirst()) : icons.keys.sorted()
for slug in wanted {
    guard let icon = icons[slug] else { print("no icon called \(slug)"); exit(1) }
    let app = URL(fileURLWithPath: "apps/\(slug)"), png = app.appendingPathComponent("icon/logo-1024.png"), set = FileManager.default.temporaryDirectory.appendingPathComponent("\(slug)-\(getpid()).iconset")
    for d in [png.deletingLastPathComponent(), app.appendingPathComponent("Resources"), set] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    let rep = render(icon), image = NSImage(size: CGSize(width: 1024, height: 1024))
    image.addRepresentation(rep)
    try rep.representation(using: .png, properties: [:])!.write(to: png)
    for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
        let px = size * scale
        let small = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: small)
        NSGraphicsContext.current!.imageInterpolation = .high
        image.draw(in: CGRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.current = nil
        try small.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    } }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    p.arguments = ["-c", "icns", set.path, "-o", app.appendingPathComponent("Resources/AppIcon.icns").path]
    try p.run(); p.waitUntilExit()
    try FileManager.default.removeItem(at: set)
    print("wrote \(slug)")
}
