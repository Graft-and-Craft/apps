import AppKit
import Darwin

/// A program, or an app with all its helpers together.
struct BusyItem: Identifiable, Equatable {
    let id: String
    let name: String
    let bundle: String?
    /// Share of one processor core, as Activity Monitor counts: 100 is one core fully used.
    var percent: Double
    var memory: Int64
    var pids: [pid_t]
    /// The names Activity Monitor shows, busiest first.
    var programs: [String]
    let isMine: Bool
    /// Part of macOS, not an app or a command someone started.
    let isSystem: Bool

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && abs(a.percent - b.percent) < 0.05 && a.memory == b.memory && a.pids == b.pids }
}

enum Busy {
    struct Sample {
        let at: Date
        /// Processor seconds used so far, and what each process is.
        let seconds: [pid_t: Double]
        let rows: [pid_t: (uid: uid_t, memory: Int64, path: String)]
    }

    /// `ps` may read every program, also macOS's own, which an app can't.
    static func sample() -> Sample? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,uid=,time=,rss=,comm="]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return parse(text, at: Date(), skip: p.processIdentifier)
    }

    static func parse(_ text: String, at: Date, skip: pid_t = 0) -> Sample {
        var seconds: [pid_t: Double] = [:], rows: [pid_t: (uid: uid_t, memory: Int64, path: String)] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard f.count == 5, let pid = pid_t(f[0]), pid != skip, let uid = uid_t(f[1]), let rss = Int64(f[3]) else { continue }
            // "12:34.56", or "1-02:03:04.56" when it has run for days.
            let dayAndTime = f[2].split(separator: "-")
            let time = dayAndTime.last!.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
            seconds[pid] = time + (dayAndTime.count > 1 ? (Double(dayAndTime[0]) ?? 0) * 86_400 : 0)
            rows[pid] = (uid, rss * 1024, String(f[4]).trimmingCharacters(in: .whitespaces))
        }
        return Sample(at: at, seconds: seconds, rows: rows)
    }

    /// How busy each program was between two samples, helpers added to their app, busiest first.
    static func compare(_ a: Sample, _ b: Sample, me: uid_t = getuid()) -> [BusyItem] {
        let elapsed = b.at.timeIntervalSince(a.at)
        guard elapsed > 0 else { return [] }
        var items: [String: BusyItem] = [:], loads: [String: [(String, Double)]] = [:]
        for (pid, row) in b.rows {
            guard let before = a.seconds[pid], let now = b.seconds[pid], now >= before else { continue }
            let percent = (now - before) / elapsed * 100
            let program = (row.path as NSString).lastPathComponent
            // An app under /System/Library is part of macOS, so it keeps its own row and explanation.
            let bundle = Processes.appBundle(in: row.path)
            // A simulator runs its own copy of many macOS programs, under the same names. They get separate rows:
            // one row would explain, and offer to quit, both as if they were the same program.
            let system = isSystem(row.path)
            let id = bundle ?? (system ? "macOS/" + program : program)
            let name = bundle.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? program
            var item = items[id] ?? BusyItem(id: id, name: name, bundle: bundle, percent: 0, memory: 0, pids: [], programs: [], isMine: row.uid == me, isSystem: system)
            item.percent += percent
            item.memory += row.memory
            item.pids.append(pid)
            items[id] = item
            loads[id, default: []].append((program, percent))
        }
        for (id, list) in loads {
            var seen = Set<String>()
            items[id]?.programs = list.sorted { ($0.1, $1.0) > ($1.1, $0.0) }.map(\.0).filter { seen.insert($0).inserted }
            items[id]?.pids.sort()
        }
        return items.values.sorted { ($0.percent, $1.name) > ($1.percent, $0.name) }
    }

    static func isSystem(_ path: String) -> Bool {
        // Safari and other apps that come with macOS live under /System too, but they're apps.
        if path.contains("/System/Applications/") || path.hasPrefix("/Applications/") { return false }
        return !path.hasPrefix("/") || path == "/sbin/launchd"   // kernel_task has no path
            || ["/System/Library/", "/System/Cryptexes/", "/System/iOSSupport/", "/System/Volumes/Preboot/", "/usr/libexec/", "/usr/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    static func plain(_ item: BusyItem) -> String {
        if let e = item.programs.lazy.compactMap(Explanations.of).first, item.isSystem { return e.what }
        if let bundle = item.bundle { return Bundle(path: bundle)?.bundleIdentifier?.hasPrefix("com.apple.") == true ? "An app from Apple." : "An app you installed." }
        return item.isSystem ? "Part of macOS, working in the background." : "A program without a window, started by you or one of your apps."
    }

    static func heat(_ state: ProcessInfo.ThermalState) -> String? {
        switch state {
        case .fair: return "Your Mac is warm."
        case .serious: return "Your Mac is hot, so macOS is slowing it down to cool it."
        case .critical: return "Your Mac is very hot. macOS is slowing it down a lot. Close what you can and let it cool."
        default: return nil
        }
    }
}

@MainActor
final class BusyModel: ObservableObject {
    @Published var items: [BusyItem] = []
    @Published var open: String?
    @Published var search = ""
    @Published var heat: String?
    @Published private(set) var asked: Set<String> = []
    let cores = ProcessInfo.processInfo.activeProcessorCount
    private var last: Busy.Sample?
    private var timer: Timer?
    private var isReading = false

    func start() {
        last = nil
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() }   // something to show after a second
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    func stop() { timer?.invalidate(); timer = nil; search = ""; open = nil }

    func refresh() {
        guard !isReading else { return }
        isReading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let sample = Busy.sample()
            DispatchQueue.main.async { [self] in
                isReading = false
                heat = Busy.heat(ProcessInfo.processInfo.thermalState)
                guard let sample else { return }
                if let last { items = Busy.compare(last, sample) }
                last = sample
                asked = asked.filter { id in items.contains { $0.id == id } }
            }
        }
    }

    var total: Double { min(100, items.reduce(0) { $0 + $1.percent } / Double(max(1, cores))) }

    var summary: String {
        guard !items.isEmpty else { return "Measuring…" }
        let share = "\(Int(total.rounded()))% of your Mac's processor is in use."
        guard let top = items.first, top.percent >= 30 else { return "Nothing is working hard. \(share)" }
        return "\(top.name) is working hardest. \(share)"
    }

    /// The busiest, or whatever matches the search, running or not.
    var shown: [BusyItem] {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !word.isEmpty else { return Array(items.filter { $0.percent >= 0.5 }.prefix(8)) }
        return Array(items.filter { $0.name.lowercased().contains(word) || $0.programs.contains { $0.lowercased().contains(word) } }.prefix(12))
    }

    /// Programs WhatsBusy can explain that match the search but aren't running now.
    var notRunning: [String] {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard word.count > 1 else { return [] }
        let running = shown.filter(\.isSystem)   // only macOS's own copy is explained in its row
        let here = Set(running.flatMap(\.programs) + running.map(\.name))
        return Array(Explanations.names.filter { name in name.lowercased().contains(word) && !here.contains { $0.hasPrefix(name) } }.prefix(5))
    }

    func quit(_ item: BusyItem) {
        guard item.isMine, !item.isSystem else { return }
        let running = item.pids.first { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular } ?? item.pids.first
        if let running { Processes.quit(running) }
        asked.insert(item.id)
    }

    func forceQuit(_ item: BusyItem) { item.pids.forEach { kill($0, SIGKILL) } }
}
