import Foundation

/// Keeps the first connected microphone of the person's list in use.
@MainActor
final class Keeper: ObservableObject {
    /// Best first. Includes microphones that aren't connected now.
    @Published private(set) var order: [Mic] = []
    @Published private(set) var connected: Set<String> = []
    @Published private(set) var current: String?
    @Published var isOn: Bool { didSet { store.set(isOn, forKey: "isOn"); check() } }
    /// Chosen for now with Use Now; ends when it's disconnected or another choice is made.
    @Published private(set) var forNow: String?
    /// The last time a switch was undone.
    @Published private(set) var lastFix: (from: String, at: Date)?
    /// Another program keeps switching back, so KeepMic gave up rather than fight it.
    @Published private(set) var gaveUp = false

    private let store: UserDefaults
    private let read: () -> (mics: [Mic], current: String?)
    private let use: (String) -> Void
    private let now: () -> Date
    private var fixes: [Date] = []

    init(store: UserDefaults = .standard, read: @escaping () -> (mics: [Mic], current: String?) = { (Audio.mics(), Audio.current()) },
         use: @escaping (String) -> Void = { Audio.use($0) }, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.read = read
        self.use = use
        self.now = now
        isOn = store.object(forKey: "isOn") as? Bool ?? true
        order = store.data(forKey: "order").flatMap { try? JSONDecoder().decode([Mic].self, from: $0) } ?? []
        check()
    }

    /// The one that should be in use.
    var wanted: Mic? {
        if let forNow, connected.contains(forNow) { return order.first { $0.uid == forNow } }
        return order.first { connected.contains($0.uid) }
    }

    func name(_ uid: String?) -> String { order.first { $0.uid == uid }?.name ?? "No microphone" }

    /// Looks at what's connected and in use, and puts the wanted microphone back.
    func check() {
        let (mics, inUse) = read()
        merge(mics, inUse: inUse)
        connected = Set(mics.map(\.uid))
        current = inUse
        if let forNow, !connected.contains(forNow) { self.forNow = nil }
        guard isOn, let wanted, let inUse, inUse != wanted.uid else { return }
        fixes = fixes.filter { now().timeIntervalSince($0) < 10 }
        guard fixes.count < 5 else { gaveUp = true; return }
        gaveUp = false
        fixes.append(now())
        lastFix = (name(inUse), now())
        use(wanted.uid)
        current = read().current
    }

    /// New microphones go last, Bluetooth ones after all others: that's the point of the app.
    private func merge(_ mics: [Mic], inUse: String?) {
        var list = order.map { old in mics.first { $0.uid == old.uid } ?? old }
        let new = mics.filter { mic in !list.contains { $0.uid == mic.uid } }
        if list.isEmpty {
            // First start: the one in use, unless it's Bluetooth, then the Mac's own.
            list = new.enumerated().sorted { a, b in
                func rank(_ m: Mic) -> Int { m.isBluetooth ? 3 : m.uid == inUse ? 0 : m.isBuiltIn ? 1 : 2 }
                return (rank(a.element), a.offset) < (rank(b.element), b.offset)
            }.map(\.element)
        } else {
            for mic in new {
                if mic.isBluetooth { list.append(mic) } else { list.insert(mic, at: list.firstIndex(where: \.isBluetooth) ?? list.count) }
            }
        }
        if list != order { order = list; save() }
    }

    private func save() { store.set(try? JSONEncoder().encode(order), forKey: "order") }

    func move(_ uid: String, by step: Int) {
        guard let i = order.firstIndex(where: { $0.uid == uid }), order.indices.contains(i + step) else { return }
        order.swapAt(i, i + step)
        forNow = nil
        fixes = []
        save()
        check()
    }

    func useNow(_ uid: String) {
        forNow = wanted?.uid == uid && forNow == nil ? nil : uid
        if order.first(where: { connected.contains($0.uid) })?.uid == uid { forNow = nil }
        fixes = []
        if isOn { check() } else { use(uid); current = read().current }
    }

    /// Only for microphones that aren't connected; they come back when they are.
    func forget(_ uid: String) {
        guard !connected.contains(uid) else { return }
        order.removeAll { $0.uid == uid }
        save()
    }
}
