import AppKit

/// `EjectIt --selftest`: makes a small disk image, holds it open with real programs, and ejects it.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.eject-it")
        t.panel()
        @MainActor @discardableResult func sh(_ command: String) -> String {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", command]
            p.standardOutput = pipe
            p.standardError = pipe
            try? p.run()
            let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return said
        }
        t.inTempFolder { dir in
            let name = "EjectTest\(getpid())", image = dir.appendingPathComponent("disk.dmg").path
            sh("hdiutil create -size 12m -fs HFS+ -volname '\(name)' '\(image)'")
            @MainActor func attach() -> Disk? {
                sh("hdiutil attach -noautoopen '\(image)'")
                return Disks.all().first { $0.name == name }
            }
            guard let disk = attach() else { return t.check("the disk image shows in the list", false, "\(Disks.all().map(\.name))") }
            t.check("the disk image shows in the list", true)
            defer { sh("hdiutil detach -force '\(disk.url.path)'") }
            t.check("the Mac's own disk doesn't", !Disks.all().contains { $0.url.path == "/" })

            // One program with a file open, one shell sitting in a folder.
            try "hello".write(to: disk.url.appendingPathComponent("notes.txt"), atomically: false, encoding: .utf8)
            try FileManager.default.createDirectory(at: disk.url.appendingPathComponent("Photos"), withIntermediateDirectories: true)
            let tail = Process()
            tail.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
            tail.arguments = ["-f", disk.url.appendingPathComponent("notes.txt").path]
            tail.standardOutput = FileHandle.nullDevice
            try tail.run()
            let shell = Process(), keep = Pipe()
            shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
            shell.arguments = ["-f", "-i"]
            shell.currentDirectoryURL = disk.url.appendingPathComponent("Photos")
            shell.standardInput = keep
            shell.standardOutput = FileHandle.nullDevice
            shell.standardError = FileHandle.nullDevice
            try shell.run()
            defer { tail.terminate(); kill(shell.processIdentifier, SIGKILL) }
            t.wait { Disks.users(of: disk).count >= 2 }
            let users = Disks.users(of: disk)
            let reader = users.first { $0.pid == tail.processIdentifier }, sitter = users.first { $0.pid == shell.processIdentifier }
            t.equal("names the open file", reader?.places ?? [], ["notes.txt"])
            t.equal("names the folder a shell is in", sitter?.places.first ?? "", "Photos")
            t.check("knows it's a shell", sitter?.isShell == true)

            // The panel, used as a person would.
            let list = DiskList()
            list.refresh()
            list.rows = list.rows.filter { $0.disk.id == disk.id }   // never touch a real disk that's plugged in
            let window = t.open(DiskView(list: list, menu: {}), size: CGSize(width: 400, height: 420))
            t.press("Eject \(name)", in: window)
            t.wait { list.rows.first?.problem != nil }
            t.equal("a disk in use says what to do", list.rows.first { $0.disk.id == disk.id }?.problem ?? "", "Quit what's using it, then eject again.")
            t.check("it's still there", Disks.all().contains { $0.id == disk.id })
            let shellTitle = sitter.map(\.title) ?? "", tailTitle = reader.map(\.title) ?? ""
            t.press("Close the shell in \(shellTitle)", in: window)
            t.check("the shell closes", t.wait { !shell.isRunning })
            t.press("Quit \(tailTitle)", in: window)
            t.check("the other program quits", t.wait { !tail.isRunning })
            t.wait { list.refresh(); return Disks.users(of: disk).isEmpty }
            t.check("nothing uses the disk now", Disks.users(of: disk).isEmpty, "\(Disks.users(of: disk).map(\.title))")
            // macOS itself may be indexing a disk this new, so allow it a few tries.
            for _ in 0..<8 where Disks.all().contains(where: { $0.id == disk.id }) {
                t.press("Eject \(name)", in: window)
                t.wait(3) { !Disks.all().contains { $0.id == disk.id } }
            }
            t.check("the disk is ejected", !Disks.all().contains { $0.id == disk.id })
            t.wait { list.note != nil }
            t.equal("and it says so", list.note ?? "", "\(name) is ejected. You can unplug it.")
            window.close()

            // Force Eject, with a file still open.
            guard let again = attach() else { return t.check("mounts again", false) }
            let holder = Process()
            holder.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
            holder.arguments = ["-f", again.url.appendingPathComponent("notes.txt").path]
            holder.standardOutput = FileHandle.nullDevice
            try holder.run()
            defer { holder.terminate() }
            t.wait { !Disks.users(of: again).isEmpty }
            var gone: Bool?
            list.eject(again, force: true) { gone = $0 }
            t.wait(15) { gone != nil }
            t.check("Force Eject works while a file is open", gone == true && !Disks.all().contains { $0.id == again.id })
        }
        t.check("explains macOS's own programs", Disks.explain("mds_stores").hasPrefix("Spotlight is indexing"))
        return t.finish()
    }
}
