import AppKit
import Darwin

/// A disk that can be ejected: a USB stick, an external drive, a disk image or a network folder.
struct Disk: Identifiable, Equatable {
    let url: URL
    let name: String
    let free: Int64?
    let size: Int64?
    let isNetwork: Bool
    var id: String { url.path }
}

/// Something that has the disk open.
struct DiskUser: Identifiable, Equatable {
    /// The app, or the program when it belongs to none.
    let owner: Processes.Owner
    /// The process that has the files open (a shell, for Terminal).
    let pid: pid_t
    let program: String
    /// Files open on the disk, and the folder a shell is in, as paths inside the disk.
    let places: [String]
    var id: pid_t { pid }
    var isShell: Bool { Processes.shells.contains(program) }

    /// "Terminal", or "Terminal (zsh)" when a program inside it is the one holding on.
    var title: String { owner.name.caseInsensitiveCompare(program) == .orderedSame || owner.bundle == Processes.appBundle(in: Processes.path(pid)) ? owner.name : "\(owner.name) (\(program))" }
}

enum Disks {
    static func all() -> [Disk] {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsRootFileSystemKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []).compactMap { url in
            guard let v = try? url.resourceValues(forKeys: keys), v.volumeIsRootFileSystem != true, url.path.hasPrefix("/Volumes/") else { return nil }
            let network = v.volumeIsLocal == false
            guard network || v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false else { return nil }
            return Disk(url: url, name: v.volumeName ?? url.lastPathComponent, free: v.volumeAvailableCapacity.map(Int64.init),
                        size: v.volumeTotalCapacity.map(Int64.init), isNetwork: network)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Every program of this person's that has something open on the disk. macOS keeps this list itself,
    /// so nothing on the disk is read.
    static func users(of disk: Disk) -> [DiskUser] {
        let path = disk.url.path
        var pids = [pid_t](repeating: 0, count: 2048)
        let bytes = proc_listpidspath(UInt32(PROC_ALL_PIDS), 0, path, UInt32(PROC_LISTPIDSPATH_PATH_IS_VOLUME), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let found = Set(pids.prefix(max(0, Int(bytes)) / MemoryLayout<pid_t>.size)).subtracting([0, getpid()])
        return found.sorted().map { pid in
            var places = Processes.openFiles(pid)
            if let folder = Processes.folder(pid) { places.insert(folder, at: 0) }
            var seen = Set<String>()
            let inside = places.filter { $0 == path || $0.hasPrefix(path + "/") }
                .map { $0 == path ? "the top folder" : String($0.dropFirst(path.count + 1)) }.filter { seen.insert($0).inserted }
            return DiskUser(owner: Processes.owner(pid), pid: pid, program: Processes.name(pid), places: inside)
        }
    }

    enum Refusal: Error, Equatable {
        /// macOS named the program that said no (this also catches macOS's own, like Spotlight).
        case busy(program: String?)
        case other(String)
    }

    static func eject(_ disk: Disk, force: Bool = false, done: @escaping @MainActor (Refusal?) -> Void) {
        if force { return forceEject(disk, done: done) }
        FileManager.default.unmountVolume(at: disk.url, options: disk.isNetwork ? [.withoutUI] : [.allPartitionsAndEjectDisk, .withoutUI]) { error in
            let refusal = error.map { error -> Refusal in
                let e = error as NSError
                let pid = (e.userInfo[NSFileManagerUnmountDissentingProcessIdentifierErrorKey] as? NSNumber)?.int32Value
                if e.code == NSFileManagerUnmountBusyError || pid != nil { return .busy(program: pid.flatMap { $0 > 0 ? Processes.name($0) : nil }) }
                return .other(e.localizedDescription)
            }
            DispatchQueue.main.async { done(refusal) }
        }
    }

    /// Unmounts even while files are open, then ejects the drive.
    private static func forceEject(_ disk: Disk, done: @escaping @MainActor (Refusal?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            func diskutil(_ arguments: [String]) -> (ok: Bool, said: String) {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
                p.arguments = arguments
                p.standardOutput = pipe
                p.standardError = pipe
                do { try p.run() } catch { return (false, error.localizedDescription) }
                let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                return (p.terminationStatus == 0, said.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            var fs = statfs()
            statfs(disk.url.path, &fs)
            let device = withUnsafePointer(to: &fs.f_mntfromname) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
            let result = diskutil(["unmount", "force", disk.url.path])
            if result.ok, !disk.isNetwork, device.hasPrefix("/dev/") { _ = diskutil(["eject", device]) }
            DispatchQueue.main.async { done(result.ok ? nil : .other(result.said)) }
        }
    }

    /// macOS's own programs that hold disks, in words.
    static func explain(_ program: String) -> String {
        switch program {
        case "mds", "mds_stores", "mdworker", "mdworker_shared", "spotlightd": return "Spotlight is indexing this disk. It usually finishes within a few minutes."
        case "backupd": return "Time Machine is backing up to this disk. Let it finish, or stop it from the Time Machine menu."
        case "fseventsd", "revisiond", "diskarbitrationd": return "macOS is finishing its own work on this disk. Try again in a moment."
        case "photolibraryd", "photoanalysisd", "mediaanalysisd": return "Photos is using a library on this disk. Quit Photos and wait a minute."
        case "smbd": return "Another computer has this disk open over file sharing."
        case "QuickLookUIService", "quicklookd", "com.apple.quicklook.ThumbnailsAgent": return "Finder is making previews of files on this disk. Try again in a moment."
        default: return "\(program) is using this disk."
        }
    }
}

/// What the panel shows, kept up to date while it's open.
@MainActor
final class DiskList: ObservableObject {
    struct Row: Identifiable, Equatable {
        var disk: Disk
        var users: [DiskUser] = []
        var isWorking = false
        /// Why it couldn't be ejected, after trying.
        var problem: String?
        var id: String { disk.id }
    }
    @Published var rows: [Row] = []
    @Published var note: String?
    /// Programs asked to quit that haven't yet.
    @Published private(set) var asked: Set<pid_t> = []
    private var timer: Timer?

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    func stop() { timer?.invalidate(); timer = nil; note = nil }

    func refresh() {
        let old = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        let now = Disks.all().map { disk -> Row in
            var row = old[disk.id] ?? Row(disk: disk)
            row.disk = disk
            row.users = Disks.users(of: disk)
            return row
        }
        if now != rows { rows = now }
        let running = asked.filter(Processes.isRunning)
        if running != asked { asked = running }
    }

    private func update(_ id: String, _ change: (inout Row) -> Void) {
        if let i = rows.firstIndex(where: { $0.id == id }) { change(&rows[i]) }
    }

    func eject(_ disk: Disk, force: Bool = false, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        note = nil
        update(disk.id) { $0.isWorking = true; $0.problem = nil }
        Disks.eject(disk, force: force) { [self] refusal in
            refresh()
            update(disk.id) { row in
                row.isWorking = false
                switch refusal {
                case nil: break
                case let .busy(program)?:
                    row.problem = !row.users.isEmpty ? "Quit what's using it, then eject again."
                        : program.map(Disks.explain) ?? "macOS is still using this disk. Try again in a moment."
                case let .other(why)?: row.problem = why
                }
            }
            if refusal == nil { note = "\(disk.name) is ejected. You can unplug it." }
            done(refusal == nil)
        }
    }

    func ejectAll() { for row in rows where !row.disk.isNetwork { eject(row.disk) } }

    func quit(_ user: DiskUser) {
        // A shell is what holds the disk, not all of Terminal; for an app's helper it's the app.
        Processes.quit(user.owner.bundle == nil || user.owner.bundle != Processes.appBundle(in: Processes.path(user.pid)) ? user.pid : user.owner.pid)
        asked.insert(user.pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }

    func forceQuit(_ user: DiskUser) {
        kill(user.pid, SIGKILL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
    }
}
