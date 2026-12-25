import AppKit
import Darwin

/// One port something on this Mac is waiting on.
struct Port: Identifiable, Equatable {
    let number: Int
    let everyone: Bool
    let pid: pid_t
    /// "Vite", "Node", "Postgres", or the app's name.
    let name: String
    let command: String
    let folder: String?
    let started: Date?
    let bundle: String?
    /// Started by the person for their own work, not by macOS or an app they use.
    let isDev: Bool
    /// Docker and OrbStack hold the ports of everything inside them, so stopping one here would stop them all.
    var isContainer: Bool { bundle.map { Ports.containers.contains(($0 as NSString).lastPathComponent) } ?? false }
    var id: String { "\(number)-\(pid)" }
    /// A database answers on a port too, but not to a browser.
    var opensInBrowser: Bool { !["Postgres", "Redis", "MySQL", "MongoDB"].contains(name) }
    var address: String { "http://localhost:\(number)" }
}

enum Ports {
    static let containers: Set<String> = ["Docker.app", "OrbStack.app", "Podman Desktop.app", "Rancher Desktop.app"]

    static func all() -> [Port] {
        let me = getpid()
        return Processes.all().filter { $0 != me }.flatMap { pid -> [Port] in
            let ports = Processes.listening(pid)
            guard !ports.isEmpty else { return [] }
            let path = Processes.path(pid), arguments = Processes.arguments(pid), folder = Processes.folder(pid)
            let bundle = Processes.appBundle(in: path)
            let isDev = isDevelopment(path: path) || bundle.map { containers.contains(($0 as NSString).lastPathComponent) } == true
            return ports.map {
                Port(number: $0.port, everyone: $0.everyone, pid: pid, name: friendlyName(path: path, arguments: arguments),
                     command: arguments.isEmpty ? path : arguments.joined(separator: " "),
                     folder: folder.flatMap { $0 == "/" ? nil : $0 }, started: Processes.started(pid), bundle: bundle, isDev: isDev)
            }
        }.sorted { ($0.number, $0.pid) < ($1.number, $1.pid) }
    }

    /// Not part of macOS and not inside an app: a server someone started, or a database.
    /// Python and Java are the exceptions: their programs come inside an app-shaped folder.
    static func isDevelopment(path: String) -> Bool {
        if path.contains("/Python.app/") || path.contains("/JavaVirtualMachines/") { return true }
        if path.contains(".app/") { return false }
        return !["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/", "/Library/PrivilegedHelperTools/"].contains { path.hasPrefix($0) }
    }

    static func friendlyName(path: String, arguments: [String]) -> String {
        if !isDevelopment(path: path), let bundle = Processes.appBundle(in: path) { return ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension }
        let program = (path as NSString).lastPathComponent, line = arguments.joined(separator: " ").lowercased()
        // The tool the program is running says more than "node" does.
        for (word, name) in [("next", "Next.js"), ("vite", "Vite"), ("webpack", "webpack"), ("astro", "Astro"), ("nuxt", "Nuxt"), ("remix", "Remix"), ("ng serve", "Angular"),
                             ("react-scripts", "Create React App"), ("storybook", "Storybook"), ("expo", "Expo"), ("manage.py", "Django"), ("uvicorn", "Uvicorn"), ("gunicorn", "Gunicorn"),
                             ("flask", "Flask"), ("jupyter", "Jupyter"), ("http.server", "Python file server"), ("rails", "Rails"), ("puma", "Puma"), ("jekyll", "Jekyll"), ("hugo", "Hugo"),
                             ("artisan", "Laravel"), ("spring", "Spring Boot"), ("wrangler", "Wrangler")]
        where line.range(of: "(^|[/ @.-])\(NSRegularExpression.escapedPattern(for: word))($|[/ :.@-])", options: .regularExpression) != nil { return name }
        let lower = program.lowercased()
        for (word, name) in [("node", "Node"), ("python", "Python"), ("ruby", "Ruby"), ("java", "Java"), ("postgres", "Postgres"), ("redis-server", "Redis"), ("mysqld", "MySQL"),
                             ("mongod", "MongoDB"), ("php", "PHP"), ("nginx", "nginx"), ("caddy", "Caddy"), ("deno", "Deno"), ("bun", "Bun"), ("ollama", "Ollama"), ("beam.smp", "Elixir or Erlang")]
        where lower.hasPrefix(word) { return name }
        return program
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        if minutes < 1 { return "less than a minute" }
        if minutes < 60 { return count(minutes, "minute") }
        return minutes < 48 * 60 ? count(minutes / 60, "hour") : count(minutes / 1440, "day")
    }

    /// Whether anything at all answers on a port, including programs only an administrator can see.
    static func isTaken(_ port: Int) -> Bool {
        guard (1...65_535).contains(port) else { return false }
        for family in [AF_INET, AF_INET6] {
            let s = socket(family, SOCK_STREAM, 0)
            guard s >= 0 else { continue }
            defer { close(s) }
            var ok: Int32 = -1
            if family == AF_INET {
                var a = sockaddr_in()
                a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET)
                a.sin_port = in_port_t(port).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
                ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
            } else {
                var a = sockaddr_in6()
                a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size); a.sin6_family = sa_family_t(AF_INET6)
                a.sin6_port = in_port_t(port).bigEndian; a.sin6_addr = in6addr_loopback
                ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) } }
            }
            if ok == 0 { return true }
        }
        return false
    }

    /// This Mac's address on the local network, Wi-Fi or cable.
    static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [(String, String)] = []
        var at = list
        while let i = at?.pointee {
            at = i.ifa_next
            let name = String(cString: i.ifa_name)
            guard name.hasPrefix("en"), let address = i.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET), Int32(i.ifa_flags) & IFF_UP != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { found.append((name, String(cString: host))) }
        }
        return found.filter { !$0.1.hasPrefix("169.254.") }.sorted { $0.0 < $1.0 }.first?.1
    }
}

@MainActor
final class PortModel: ObservableObject {
    @Published var ports: [Port] = []
    @Published var search = "" { didSet { checkTaken() } }
    @Published var showsOthers = false
    @Published var localAddress: String?
    /// The typed port is used by something this app can't see.
    @Published private(set) var takenByOther: Int?
    @Published var copied: String?
    @Published private(set) var asked: Set<pid_t> = []
    private var timer: Timer?
    private var isReading = false
    private let queue = DispatchQueue(label: "ports", qos: .userInitiated)

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    func stop() { timer?.invalidate(); timer = nil; search = ""; copied = nil }

    func refresh() {
        guard !isReading else { return }
        isReading = true
        queue.async {
            let ports = Ports.all(), address = Ports.localAddress()
            DispatchQueue.main.async { [self] in
                isReading = false
                if self.ports != ports { self.ports = ports }
                if localAddress != address { localAddress = address }
                let running = asked.filter(Processes.isRunning)
                if asked != running { asked = running }
                checkTaken()
            }
        }
    }

    /// Matches the port, the program, its command and its folder.
    var matching: [Port] {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        let wanted = word.hasPrefix(":") ? String(word.dropFirst()) : word
        guard !wanted.isEmpty else { return ports }
        return ports.filter { p in
            Int(wanted) != nil ? String(p.number).hasPrefix(wanted)
                : [p.name, p.command, p.folder ?? ""].contains { $0.lowercased().contains(wanted) }
        }
    }
    var dev: [Port] { matching.filter(\.isDev) }
    var others: [Port] { matching.filter { !$0.isDev } }
    var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    private func checkTaken() {
        let digits = search.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        guard let number = Int(digits), !ports.contains(where: { $0.number == number }) else { takenByOther = nil; return }
        queue.async { let taken = Ports.isTaken(number); DispatchQueue.main.async { [self] in
            if Int(search.trimmingCharacters(in: CharacterSet(charactersIn: " :"))) == number { takenByOther = taken ? number : nil }
        } }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = text
    }

    func stopProgram(_ port: Port) {
        Processes.quit(port.pid)
        asked.insert(port.pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
    }

    func forceStop(_ port: Port) {
        kill(port.pid, SIGKILL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
    }
}
