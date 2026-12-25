import AppKit

/// `CleanZip --selftest`: makes and cleans real zips, and checks them with macOS's own unzip.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.cleanzip")
        var crc = CRC32()
        crc.add(Data("123456789".utf8))
        t.equal("the checksum is the standard one", crc.value, 0xCBF4_3926)
        @MainActor @discardableResult func sh(_ command: String, in dir: URL) -> (code: Int32, out: String) {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", command]
            p.currentDirectoryURL = dir
            p.standardOutput = pipe
            p.standardError = pipe
            try? p.run()
            let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return (p.terminationStatus, said)
        }
        @MainActor func names(_ zip: URL) -> [String] { ((try? ZipReader(zip))?.entries.map(\.name) ?? []).sorted() }

        t.inTempFolder { dir in
            // A folder as Finder leaves it: layout files, tags, an accent, a program, a link, a big file.
            let trip = dir.appendingPathComponent("Trip"), deep = trip.appendingPathComponent("Day 1")
            try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: trip.appendingPathComponent("Empty"), withIntermediateDirectories: true)
            try "notes".write(to: trip.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
            try "café".write(to: deep.appendingPathComponent("cafe\u{301} menü.txt"), atomically: true, encoding: .utf8)
            try "#!/bin/sh\necho ran".write(to: trip.appendingPathComponent("run.sh"), atomically: true, encoding: .utf8)
            try Data().write(to: trip.appendingPathComponent("empty.txt"))
            var big = Data(capacity: 5_000_000)
            for i in 0..<1_250_000 { withUnsafeBytes(of: UInt32(truncatingIfNeeded: i &* 2_654_435_761)) { big.append(contentsOf: $0) } }
            try big.write(to: deep.appendingPathComponent("big.bin"))
            sh("chmod +x Trip/run.sh; ln -s notes.txt Trip/link; xattr -w com.example.tag red Trip/notes.txt; touch Trip/.DS_Store 'Trip/Day 1/.DS_Store'; printf '\\000\\005\\026\\007rest' > Trip/._notes.txt", in: dir)

            let made = try Cleaner.zip([trip])
            t.equal("is named after the folder", made.url.lastPathComponent, "Trip.zip")
            t.equal("leaves out the Mac-only files", made.leftOut, 3)
            t.equal("keeps everything else", names(made.url), ["Trip/", "Trip/Day 1/", "Trip/Day 1/big.bin", "Trip/Day 1/caf\u{E9} men\u{FC}.txt", "Trip/Empty/", "Trip/empty.txt", "Trip/link", "Trip/notes.txt", "Trip/run.sh"])
            let test = sh("/usr/bin/unzip -t Trip.zip", in: dir)
            t.check("unzip finds no errors", test.code == 0 && test.out.contains("No errors detected"), test.out)
            let out = dir.appendingPathComponent("out")
            sh("mkdir out; /usr/bin/ditto -x -k Trip.zip out", in: dir)
            t.check("Finder's own unzipper gets the same bytes", (try? Data(contentsOf: out.appendingPathComponent("Trip/Day 1/big.bin"))) == big)
            t.equal("programs still run", sh("./run.sh", in: out.appendingPathComponent("Trip")).out, "ran\n")
            t.equal("links still work", (try? String(contentsOf: out.appendingPathComponent("Trip/link"), encoding: .utf8)) ?? "", "notes")
            // Bit 11 of the flags tells Windows that names are UTF-8.
            let raw = try Data(contentsOf: made.url)
            t.equal("names are marked for Windows", raw[7] & 0x08, 0x08)
            t.equal("a second zip doesn't replace the first", try Cleaner.zip([trip]).url.lastPathComponent, "Trip 2.zip")
            let two = try Cleaner.zip([trip.appendingPathComponent("notes.txt"), out.appendingPathComponent("Trip/notes.txt")])
            t.equal("two files with one name both go in", names(two.url), ["notes 2.txt", "notes.txt"])

            // Clean a zip made the usual way, by Finder's zipper.
            sh("/usr/bin/ditto -c -k --sequesterRsrc --keepParent Trip Finder.zip", in: dir)
            let finder = dir.appendingPathComponent("Finder.zip")
            t.check("a Finder zip has Mac-only files", names(finder).contains { $0.hasPrefix("__MACOSX/") }, names(finder).joined(separator: ", "))
            let cleaned = try Cleaner.cleanZip(finder)
            t.equal("the clean copy has its own name", cleaned?.url.lastPathComponent ?? "", "Finder clean.zip")
            t.check("the clean copy has none", cleaned.map { !names($0.url).contains(where: MacJunk.isJunk(path:)) } == true)
            t.check("and all your files", cleaned.map { names($0.url).contains("Trip/notes.txt") && names($0.url).count == names(finder).count - $0.leftOut } == true)
            t.equal("unzip finds no errors in it", sh("/usr/bin/unzip -tq 'Finder clean.zip'", in: dir).code, 0)
            t.check("a clean zip is left alone", try Cleaner.cleanZip(made.url) == nil)
            sh("/usr/bin/zip -q -P secret -r locked.zip Trip", in: dir)
            _ = try Cleaner.cleanZip(dir.appendingPathComponent("locked.zip"))
            t.equal("a zip with a password keeps it", sh("/usr/bin/unzip -tq -P secret 'locked clean.zip'", in: dir).code, 0)
            t.check("and still needs it", sh("/usr/bin/unzip -tq -P wrong 'locked clean.zip'", in: dir).code != 0)
            try raw.prefix(raw.count - 200).write(to: dir.appendingPathComponent("cut.zip"))
            t.check("a cut-off zip is refused", (try? ZipReader(dir.appendingPathComponent("cut.zip"))) == nil)

            // A folder: only real leftovers go, and nothing inside apps.
            let stick = dir.appendingPathComponent("Stick")
            sh("cp -R Trip Stick; echo mine > Stick/._mine; mkdir -p Stick/Tool.app/Contents; touch Stick/Tool.app/Contents/.DS_Store", in: dir)
            let model = CleanModel()
            let window = t.open(CleanView(model: model, choose: {}, chooseFolder: {}), size: CGSize(width: 520, height: 700))
            model.look(in: stick)
            t.wait { model.found != nil }
            t.equal("finds the Mac-only files in a folder", model.found?.files.count ?? 0, 3)
            t.check("deletes nothing before a yes", FileManager.default.fileExists(atPath: stick.appendingPathComponent(".DS_Store").path))
            t.press("Delete 3 Files", in: window)
            t.wait { !model.lines.isEmpty }
            t.check("deletes them after it", !FileManager.default.fileExists(atPath: stick.appendingPathComponent(".DS_Store").path))
            t.check("keeps your own file that starts with ._", FileManager.default.fileExists(atPath: stick.appendingPathComponent("._mine").path))
            t.check("keeps files inside apps", FileManager.default.fileExists(atPath: stick.appendingPathComponent("Tool.app/Contents/.DS_Store").path))
            model.drop([finder])
            t.wait { model.lines.count == 2 }
            t.equal("dropping a zip cleans it", model.lines.first?.title ?? "", "Finder clean 2.zip")
            model.drop([stick])
            t.wait { model.lines.count == 3 }
            t.equal("dropping a folder zips it", model.lines.first?.title ?? "", "Stick.zip")
            let bad = dir.appendingPathComponent("bad.zip")
            try "hello".write(to: bad, atomically: true, encoding: .utf8)
            model.drop([bad])
            t.wait { model.lines.count == 4 }
            t.equal("a file that isn't a zip says so", model.lines.first?.detail ?? "", "This isn't a zip file.")
            window.close()
            t.check("leaves no unfinished files", !((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).contains { $0.hasSuffix(".part") })

            // A USB stick: exFAT can't hold tags, so macOS really writes "._" files there.
            sh("hdiutil create -size 20m -fs ExFAT -volname 'CZ\(getpid())' stick.dmg && hdiutil attach -nobrowse stick.dmg", in: dir)
            let usb = URL(fileURLWithPath: "/Volumes/CZ\(getpid())")
            defer { sh("hdiutil detach -force '\(usb.path)'", in: dir) }
            sh("cp Trip/notes.txt '\(usb.path)/'; xattr -w com.example.tag red '\(usb.path)/notes.txt'; touch '\(usb.path)/.DS_Store'", in: dir)
            let on = Cleaner.junk(in: usb).files
            t.equal("finds what macOS left on a USB stick", on.map(\.lastPathComponent).sorted(), [".DS_Store", "._.DS_Store", "._notes.txt"])
            _ = Cleaner.remove(on)
            t.equal("deletes it", Cleaner.junk(in: usb).files.count, 0)
            t.equal("the stick shows only your file", try Cleaner.names(in: usb).filter { !$0.hasPrefix(".") || MacJunk.isJunk($0) && !$0.hasPrefix(".fsev") && !$0.hasPrefix(".Sp") && !$0.hasPrefix(".Tr") }, ["notes.txt"])
            t.equal("which still opens", (try? String(contentsOf: usb.appendingPathComponent("notes.txt"), encoding: .utf8)) ?? "", "notes")

            // More files than a plain zip can count, and one over 4 GB (mostly empty, so it packs small).
            if CommandLine.arguments.contains("--big") {
                let many = dir.appendingPathComponent("many")
                try FileManager.default.createDirectory(at: many, withIntermediateDirectories: true)
                for i in 0..<66_000 { FileManager.default.createFile(atPath: many.appendingPathComponent("\(i)").path, contents: nil) }
                let zip = try Cleaner.zip([many]).url
                t.equal("66,000 files", names(zip).count, 66_001)
                t.equal("unzip agrees", sh("/usr/bin/python3 -c \"import zipfile;print(len(zipfile.ZipFile('many.zip').namelist()))\"", in: dir).out, "66001\n")
                sh("/usr/sbin/mkfile -n 5g huge.bin; printf end | dd of=huge.bin bs=1 seek=5368709117 conv=notrunc 2>/dev/null", in: dir)
                _ = try Cleaner.zip([dir.appendingPathComponent("huge.bin"), trip], to: dir.appendingPathComponent("huge.zip"))
                t.equal("a 5 GB file", sh("/usr/bin/python3 -c \"import zipfile;z=zipfile.ZipFile('huge.zip');print(z.testzip(),z.getinfo('huge.bin').file_size)\"", in: dir).out, "None 5368709120\n")
            }
        }
        return t.finish()
    }
}
