import AppKit
import Darwin

/// `PortList --selftest`: starts real servers on free ports, finds them, opens and stops them.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.portlist")
        t.panel()

        // Names, from the command lines these tools really run with.
        func name(_ path: String, _ arguments: String) -> String { Ports.friendlyName(path: path, arguments: arguments.components(separatedBy: " ")) }
        t.equal("Next.js", name("/opt/homebrew/bin/node", "node /p/node_modules/.bin/next dev -p 3100"), "Next.js")
        t.equal("Vite", name("/opt/homebrew/bin/node", "node /p/node_modules/vite/bin/vite.js"), "Vite")
        t.equal("a project called nextcloud isn't Next.js", name("/opt/homebrew/bin/node", "node /p/nextcloud/server.js"), "Node")
        t.equal("Django", name("/usr/bin/python3", "python3 manage.py runserver"), "Django")
        t.equal("says how long, in words", [20, 61, 2520, 3700, 90_000, 200_000].map(Ports.duration), ["less than a minute", "1 minute", "42 minutes", "1 hour", "25 hours", "2 days"])
        t.equal("Postgres", name("/opt/homebrew/bin/postgres", "postgres -D /data"), "Postgres")
        t.equal("an app's helper has the app's name", name("/Applications/Slack.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper", "Helper"), "Slack")
        t.check("macOS's own aren't yours", !Ports.isDevelopment(path: "/usr/libexec/rapportd") && !Ports.isDevelopment(path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"))
        t.check("Python is yours, though it sits in an app folder", Ports.isDevelopment(path: "/Library/Frameworks/Python.framework/Versions/3/Resources/Python.app/Contents/MacOS/Python"))

        t.inTempFolder { dir in
            // Two real servers: one for this Mac only, one for the whole network, plus one that ignores being asked to stop.
            try "It works".write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
            func server(_ code: String) throws -> Process {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                p.arguments = ["-c", code]
                p.currentDirectoryURL = dir
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try p.run()
                return p
            }
            let serve = "import http.server,socketserver;socketserver.TCPServer(('%@',0),http.server.SimpleHTTPRequestHandler).serve_forever()"
            let mine = try server(serve.replacingOccurrences(of: "%@", with: "127.0.0.1")), shared = try server(serve.replacingOccurrences(of: "%@", with: ""))
            let six = try server("import socket,time;s=socket.socket(socket.AF_INET6);s.bind(('::1',0));s.listen();time.sleep(60)")
            let stubborn = try server("import signal,socket,time;signal.signal(signal.SIGTERM,signal.SIG_IGN);s=socket.socket();s.bind(('127.0.0.1',0));s.listen();time.sleep(60)")
            let all = [mine, shared, six, stubborn]
            defer { all.forEach { kill($0.processIdentifier, SIGKILL) } }
            // The python3 stub starts the real Python as itself, so the process keeps its number.
            func port(_ p: Process) -> Port? { Ports.all().first { $0.pid == p.processIdentifier } }
            t.wait(15) { all.allSatisfy { port($0) != nil } }
            guard let a = port(mine), let b = port(shared), let c = port(six), let d = port(stubborn) else { return t.check("finds all four servers", false, "\(all.map { port($0) == nil })") }
            t.check("finds all four servers", true)
            t.equal("knows a server for this Mac only", a.everyone, false)
            t.equal("knows a server open to the network", b.everyone, true)
            t.equal("knows ::1 is this Mac only", c.everyone, false)
            t.equal("names the project folder", a.folder.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } ?? "", dir.resolvingSymlinksInPath().path)
            t.check("lists them with your servers", a.isDev && a.name.hasPrefix("Python"), "\(a.name) at \(Processes.path(a.pid))")
            t.check("knows when it started", a.started.map { abs($0.timeIntervalSinceNow) < 60 } == true)
            t.equal("its address opens the page", (try? String(contentsOf: URL(string: a.address + "/index.html")!, encoding: .utf8)) ?? "", "It works")
            if let host = Ports.localAddress() {
                t.equal("the network address opens it too", (try? String(contentsOf: URL(string: "http://\(host):\(b.number)/index.html")!, encoding: .utf8)) ?? "", "It works")
            }

            // The panel.
            let model = PortModel()
            model.refresh()
            t.wait { !model.ports.isEmpty }
            model.search = String(a.number)
            t.equal("finds a port by number", model.matching.map(\.number), [a.number])
            model.search = dir.lastPathComponent
            t.equal("finds servers by folder", Set(model.matching.map(\.pid)), Set(all.map(\.processIdentifier)))
            let window = t.open(PortView(model: model, menu: {}), size: CGSize(width: 440, height: 560))
            t.press("Stop \(a.name) on \(a.number)", in: window)
            t.check("Stop stops it", t.wait { !mine.isRunning })
            t.wait { !model.ports.contains { $0.pid == mine.processIdentifier } }
            t.check("and it leaves the list", !model.ports.contains { $0.pid == mine.processIdentifier })
            t.press("Stop \(d.name) on \(d.number)", in: window)
            t.wait(1.5) { false }
            t.check("a stubborn one offers Force", t.labels(in: window).contains("Force \(d.name) on \(d.number) to stop"))
            model.forceStop(d)
            t.check("which stops it", t.wait { !stubborn.isRunning })

            // A free port, and one held by something this app can't see.
            model.search = String(a.number)
            t.wait(1) { false }
            t.check("a free port says so", t.labels(in: window).contains("Port \(a.number) is free."), t.labels(in: window).joined(separator: " | "))
            t.check("a used port is known to be taken", Ports.isTaken(b.number) && Ports.isTaken(c.number) && !Ports.isTaken(a.number))
            window.close()
        }
        return t.finish()
    }
}
