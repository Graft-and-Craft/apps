import AppKit
import Darwin

/// `WhatsBusy --selftest`: measures a program that really keeps one core busy, and checks the explanations.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.whatsbusy")
        t.panel()

        // Reading ps: minutes, hours and days, and names with spaces.
        let start = Date(timeIntervalSince1970: 0)
        let a = Busy.parse("  10  501   0:01.50  2048 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome\n  11  501  10:00.00  1024 /Applications/Google Chrome.app/Contents/Frameworks/H.app/Contents/MacOS/Google Chrome Helper\n  12    0 1-00:00:01.00  512 /usr/libexec/rapportd", at: start)
        t.equal("reads minutes", a.seconds[11] ?? 0, 600)
        t.equal("reads days", a.seconds[12] ?? 0, 86_401)
        let b = Busy.parse("10 501 0:02.50 2048 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome\n11 501 10:03.00 1024 /Applications/Google Chrome.app/Contents/Frameworks/H.app/Contents/MacOS/Google Chrome Helper\n12 0 1-00:00:01.00 512 /usr/libexec/rapportd", at: start.addingTimeInterval(2))
        let both = Busy.compare(a, b, me: 501)
        t.equal("an app and its helpers are one row", both.map(\.name), ["Google Chrome", "rapportd"])
        t.check("their work is added up", abs(both[0].percent - 200) < 0.01 && both[0].memory == 3072 * 1024)
        t.equal("the busiest helper comes first", both[0].programs, ["Google Chrome Helper", "Google Chrome"])
        t.check("tells macOS's own from yours", Busy.isSystem("/usr/libexec/rapportd") && Busy.isSystem("kernel_task") && !Busy.isSystem("/usr/bin/yes") && !Busy.isSystem("/System/Applications/Music.app/Contents/MacOS/Music") && !Busy.isSystem("/opt/homebrew/bin/node") && !Busy.isSystem("/System/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari") && Busy.isSystem("/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"))
        t.check("an app isn't called part of macOS", !both[0].isSystem && both[1].isSystem)
        // The Mac's own program and a simulator's copy of it, in both orders.
        let own = "501 0:01.00 512 /System/Library/PrivateFrameworks/PhotoAnalysis.framework/Versions/A/Support/photoanalysisd"
        let copy = "501 0:01.00 512 /Library/Developer/CoreSimulator/Volumes/iOS/RuntimeRoot/System/Library/PrivateFrameworks/PhotoAnalysis.framework/Support/photoanalysisd"
        for (first, second) in [(own, copy), (copy, own)] {
            let text = "20 \(first)\n21 \(second)"
            let two = Busy.compare(Busy.parse(text, at: start), Busy.parse(text, at: start.addingTimeInterval(2)), me: 501)
            t.equal("macOS's program and a simulator's copy are two rows", two.map(\.isSystem).sorted { $0 && !$1 }, [true, false])
            t.check("each row has only its own programs", two.allSatisfy { $0.pids.count == 1 } && Set(two.map(\.id)).count == 2)
            t.equal("only macOS's own gets the explanation", two.filter { Busy.plain($0).hasPrefix("Photos,") }.map(\.isSystem), [true])
        }

        // A real program that keeps one core busy.
        let yes = Process()
        yes.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
        yes.standardOutput = FileHandle.nullDevice
        do { try yes.run() } catch { t.check("starts a busy program", false) }
        defer { yes.terminate() }
        t.settle(0.3)
        let one = Busy.sample()
        t.settle(1.5)
        let two = Busy.sample()
        guard let one, let two else { t.check("ps answers", false); return t.finish() }
        let found = Busy.compare(one, two)
        let mine = found.first { $0.pids.contains(yes.processIdentifier) }
        t.check("measures one busy core as about 100%", mine.map { $0.percent > 60 && $0.percent < 115 } == true, "\(mine?.percent ?? -1)")
        t.check("sees macOS's own programs", found.contains { $0.name == "WindowServer" } && found.contains { $0.name == "launchd" })

        // The panel.
        let model = BusyModel()
        model.refresh()
        t.settle(1)
        model.refresh()
        t.wait { !model.items.isEmpty }
        model.search = "yes"
        let window = t.open(BusyView(model: model, menu: {}), size: CGSize(width: 440, height: 560))
        t.check("search finds a running program", model.shown.contains { $0.name == "yes" })
        model.open = "yes"
        t.press("Quit yes", in: window)
        t.check("Quit stops it", t.wait { !yes.isRunning })
        model.search = "photoanal"
        t.settle()
        model.open = model.shown.first(where: \.isSystem)?.id ?? "photoanalysisd"
        t.check("looks up a name, running or not", t.labels(in: window).contains { $0.hasPrefix("New pictures arrived") }, t.labels(in: window).joined(separator: " | "))
        model.search = "zzqq"
        t.check("says when it doesn't know", t.labels(in: window).contains { $0.contains("doesn't know it") })
        window.close()
        if let server = model.items.first(where: { $0.name == "WindowServer" }) {
            model.quit(server)
            t.check("never quits part of macOS", !model.asked.contains(server.id))
        }

        // The words.
        for name in ["kernel_task", "WindowServer", "mds_stores", "mdworker_shared", "photoanalysisd", "accountsd", "rapportd", "bird", "nsurlsessiond", "com.apple.WebKit.WebContent", "XProtectRemediatorSheepSwap"] {
            t.check("explains \(name)", Explanations.of(name) != nil)
        }
        t.check("doesn't guess", Explanations.of("mydockerthing") == nil && Explanations.of("birdsong") == nil)
        t.check("every explanation is whole", Explanations.names.allSatisfy { let e = Explanations.of($0)!; return [e.what, e.busy, e.help].allSatisfy { $0.hasSuffix(".") && $0.count > 4 } })
        return t.finish()
    }
}
