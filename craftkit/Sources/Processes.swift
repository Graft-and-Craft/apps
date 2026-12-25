import AppKit
import Darwin

/// What macOS says about running programs, read with the calls Activity Monitor and lsof use.
/// Without an administrator password only the person's own programs show their files and ports.
enum Processes {
    static func all() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(max(0, Int(n))).filter { $0 > 0 }
    }

    static func path(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    }

    static func name(_ pid: pid_t) -> String {
        let path = path(pid)
        if !path.isEmpty { return (path as NSString).lastPathComponent }
        var buffer = [CChar](repeating: 0, count: 256)
        return proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : "Process \(pid)"
    }

    static func parent(_ pid: pid_t) -> pid_t {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        return sysctl(&mib, 4, &info, &size, nil, 0) == 0 && size > 0 ? info.kp_eproc.e_ppid : 0
    }

    static func isRunning(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 || errno == EPERM }

    /// When it started.
    static func started(_ pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
    }

    /// The folder it works in (for a shell, where `cd` last went).
    static func folder(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return text(&info.pvi_cdir.vip_path)
    }

    private static func text<T>(_ tuple: inout T) -> String {
        withUnsafePointer(to: &tuple) { $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) { String(cString: $0) } }
    }

    private static func descriptors(_ pid: pid_t) -> [proc_fdinfo] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 16)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.stride))
        return Array(fds.prefix(max(0, Int(got)) / MemoryLayout<proc_fdinfo>.stride))
    }

    static func openFiles(_ pid: pid_t) -> [String] {
        descriptors(pid).filter { $0.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) }.compactMap { fd in
            var info = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { return nil }
            return text(&info.pvip.vip_path)
        }
    }

    struct Listener: Hashable {
        let port: Int
        /// Reachable from other devices on the network, not only from this Mac.
        let everyone: Bool
    }

    /// The TCP ports it's waiting for connections on.
    static func listening(_ pid: pid_t) -> [Listener] {
        var found: [Int: Bool] = [:]
        for fd in descriptors(pid) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                  info.psi.soi_kind == Int32(SOCKINFO_TCP), info.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            let socket = info.psi.soi_proto.pri_tcp.tcpsi_ini
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: socket.insi_lport)))
            let v4 = Int32(socket.insi_vflag) & INI_IPV4 != 0
            let v6 = Int32(socket.insi_vflag) & INI_IPV6 != 0
            var a = socket.insi_laddr
            let bytes = withUnsafeBytes(of: &a) { Array($0) }   // 16 bytes; an IPv4 address is the last four
            // Loopback: 127.x.x.x, or ::1. Anything else can be reached from outside.
            let local = v6 && !v4 ? bytes == [UInt8](repeating: 0, count: 15) + [1] : bytes[12] == 127
            found[port] = (found[port] ?? false) || !local
        }
        return found.map { Listener(port: $0.key, everyone: $0.value) }.sorted { $0.port < $1.port }
    }

    /// Its command line, program first.
    static func arguments(_ pid: pid_t) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return [] }
        let count = buffer.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        var i = 4
        while i < size, buffer[i] != 0 { i += 1 }   // the program's path
        while i < size, buffer[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < count, i < size {
            let start = i
            while i < size, buffer[i] != 0 { i += 1 }
            out.append(String(decoding: buffer[start..<i], as: UTF8.self))
            i += 1
        }
        return out
    }

    // MARK: Which app is it

    /// The outermost app a path is in: ".../Google Chrome.app/…/Helper.app/…" is Google Chrome.
    static func appBundle(in path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    struct Owner: Equatable {
        /// What a person calls it: "Terminal", "Google Chrome", or the program's own name.
        let name: String
        let bundle: String?
        /// The process to quit: the app's main one, or the program itself.
        let pid: pid_t
    }

    /// The app a process belongs to: the one it's part of, or the one it was started from (a shell in Terminal).
    static func owner(_ pid: pid_t) -> Owner {
        var at = pid
        for _ in 0..<20 {
            guard at > 1 else { break }
            if let bundle = appBundle(in: path(at)) {
                let running = NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == bundle }
                let name = running?.localizedName ?? ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
                return Owner(name: name, bundle: bundle, pid: running?.processIdentifier ?? at)
            }
            at = parent(at)
        }
        return Owner(name: name(pid), bundle: nil, pid: pid)
    }

    static func icon(_ bundle: String?) -> NSImage {
        bundle.map { NSWorkspace.shared.icon(forFile: $0) } ?? NSWorkspace.shared.icon(for: .unixExecutable)
    }

    static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "tcsh", "ksh", "dash"]

    /// Asks a program to quit, the way it expects: an app as from its Quit menu (it can still ask about
    /// unsaved work), a shell as when its window closes (shells ignore the usual signal), others with SIGTERM.
    @MainActor @discardableResult
    static func quit(_ pid: pid_t) -> Bool {
        if let app = NSRunningApplication(processIdentifier: pid), app.bundleURL != nil, app.activationPolicy != .prohibited { return app.terminate() }
        return kill(pid, shells.contains(name(pid)) ? SIGHUP : SIGTERM) == 0
    }
}
