import AppKit
import ImageIO
import UniformTypeIdentifiers

/// `NextPic --selftest`: goes through a folder of real pictures in every common format.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.nextpic")
        t.inTempFolder { dir in
            func image(_ w: Int, _ h: Int, _ gray: CGFloat) -> CGImage {
                let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                c.setFillColor(CGColor(gray: gray, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: h - h / 4, width: w / 4, height: h / 4))   // red marks the top left
                return c.makeImage()!
            }
            @discardableResult func save(_ name: String, _ type: UTType, _ i: CGImage, orientation: Int = 1, frames: Int = 1) -> URL {
                let url = dir.appendingPathComponent(name), d = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames, nil)!
                for _ in 0..<frames { CGImageDestinationAddImage(d, i, [kCGImagePropertyOrientation: orientation] as CFDictionary) }
                CGImageDestinationFinalize(d)
                return url
            }
            let first = save("IMG_1.jpg", .jpeg, image(400, 200, 0.2))
            save("IMG_2.png", .png, image(200, 400, 0.4))
            save("IMG_10.heic", .heic, image(300, 300, 0.6))
            save("IMG_11.gif", .gif, image(50, 50, 0.5), frames: 3)
            save("IMG_12.jpg", .jpeg, image(400, 200, 0.5), orientation: 6)
            save("IMG_13.tiff", .tiff, image(6000, 4000, 0.5))
            try "<svg xmlns='http://www.w3.org/2000/svg' width='40' height='20'><rect width='40' height='20' fill='blue'/></svg>".write(to: dir.appendingPathComponent("IMG_14.svg"), atomically: true, encoding: .utf8)
            try "not a picture".write(to: dir.appendingPathComponent("IMG_15.jpg"), atomically: true, encoding: .utf8)
            for other in ["notes.txt", ".hidden.jpg", "movie.mov"] { try "x".write(to: dir.appendingPathComponent(other), atomically: true, encoding: .utf8) }

            let roll = Roll(order: .name)
            let window = t.open(PicView(roll: roll, choose: {}, makeDefault: {}), size: CGSize(width: 900, height: 600))
            t.check("starts by asking for a picture", t.labels(in: window).contains("Drop a picture or a folder here"))
            @MainActor func name() -> String { roll.current?.lastPathComponent ?? "" }
            roll.open([first])
            t.equal("opening one picture finds all in the folder, in Finder's order", roll.pictures.map(\.lastPathComponent), ["IMG_1.jpg", "IMG_2.png", "IMG_10.heic", "IMG_11.gif", "IMG_12.jpg", "IMG_13.tiff", "IMG_14.svg", "IMG_15.jpg"])
            t.wait { roll.image?.width == 400 }
            t.press("Next picture", in: window)
            t.equal("next goes to the next", name(), "IMG_2.png")
            t.check("and shows it", t.wait { roll.image?.width == 200 && roll.image?.height == 400 })
            t.press("Previous picture", in: window); t.press("Previous picture", in: window)
            t.equal("previous from the first goes to the last", name(), "IMG_15.jpg")
            t.check("a damaged picture says so", t.wait { roll.problem?.contains("can't be read") == true })
            t.press("Next picture", in: window)
            t.check("and doesn't get in the way", name() == "IMG_1.jpg" && roll.problem == nil)
            roll.go(to: 2)
            t.check("shows HEIC", t.wait { roll.image?.width == 300 })
            roll.go(to: 3)
            t.check("plays a GIF", t.wait { roll.moving != nil })
            roll.go(to: 4)
            t.check("turns a phone photo upright", t.wait { roll.image?.width == 200 && roll.image?.height == 400 })
            t.check("and gives its upright size", t.wait { roll.details.hasPrefix("200 × 400") }, roll.details)
            roll.go(to: 6)
            t.check("shows SVG", t.wait { (roll.image?.width ?? 0) >= 1000 }, "\(roll.image?.width ?? 0)")
            roll.go(to: 5)
            t.check("shows a large picture", t.wait { roll.image != nil && roll.image!.width <= 6000 && roll.image!.width > 1000 })
            t.press("Zoom in", in: window)
            t.check("zooming in reads every pixel", t.wait { roll.image?.width == 6000 } && roll.zoom == 1.5)
            t.press("Zoom out", in: window)
            t.press("Turn on screen", in: window)
            t.equal("turning is for the screen only", roll.turns, 1)
            t.press("Next picture", in: window)
            t.check("the next picture starts upright and whole", roll.turns == 0 && roll.zoom == 1)
            typealias View = Canvas.CanvasView
            t.equal("a small picture isn't blown up", View.fit(CGSize(width: 100, height: 50), in: CGSize(width: 800, height: 600), scale: 2, zoom: 1), CGSize(width: 50, height: 25))
            t.equal("a large one is shown whole", View.fit(CGSize(width: 4000, height: 2000), in: CGSize(width: 800, height: 600), scale: 2, zoom: 1), CGSize(width: 800, height: 400))

            // The Trash, and back.
            roll.go(to: 1)
            t.press("Move to Trash", in: window)
            t.check("Trash takes the file and shows the next", !FileManager.default.fileExists(atPath: dir.appendingPathComponent("IMG_2.png").path) && name() == "IMG_10.heic")
            t.press("Put Back", in: window)
            t.check("Put Back returns it", FileManager.default.fileExists(atPath: dir.appendingPathComponent("IMG_2.png").path) && name() == "IMG_2.png" && roll.pictures.count == 8)

            // Dates, new files, folders, a choice of files.
            for (i, u) in roll.pictures.enumerated() { try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(i) * 100)], ofItemAtPath: u.path) }
            let before = UserDefaults.standard.string(forKey: "order")
            defer { UserDefaults.standard.set(before, forKey: "order") }
            roll.order = .newest
            t.check("newest first, keeping your place", roll.pictures.first?.lastPathComponent == "IMG_15.jpg" && name() == "IMG_2.png")
            roll.order = .name
            save("IMG_3.png", .png, image(10, 10, 1))
            roll.refresh()
            t.check("a new picture joins in, keeping your place", roll.pictures.map(\.lastPathComponent)[2] == "IMG_3.png" && name() == "IMG_2.png")
            roll.open([dir])
            t.equal("a folder opens at its first picture", name(), "IMG_1.jpg")
            roll.open([dir.appendingPathComponent("IMG_3.png"), first])
            t.equal("several pictures show just those", roll.pictures.count, 2)
            let empty = dir.appendingPathComponent("Empty")
            try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
            roll.open([empty])
            t.equal("an empty folder says so", roll.problem ?? "", "There are no pictures in Empty.")
            window.close()
        }
        return t.finish()
    }
}
