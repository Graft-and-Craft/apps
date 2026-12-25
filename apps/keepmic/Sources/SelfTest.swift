import AppKit
import CoreAudio

/// `KeepMic --selftest`: checks the rules with made-up microphones, then with a real extra input device
/// that macOS lists like any other. The Mac's own choice is put back at the end.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.keepmic")
        t.panel()
        let suite = "app.graftandcraft.keepmic.selftest"
        let store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        defer { store.removePersistentDomain(forName: suite) }

        let mac = Mic(uid: "mac", name: "Mac", isBluetooth: false, isBuiltIn: true), usb = Mic(uid: "usb", name: "USB", isBluetooth: false, isBuiltIn: false)
        let pods = Mic(uid: "pods", name: "AirPods", isBluetooth: true, isBuiltIn: false)
        var mics = [pods, mac], inUse: String? = "pods", clock = Date(timeIntervalSince1970: 0)
        let make = { Keeper(store: store, read: { (mics, inUse) }, use: { inUse = $0 }, now: { clock }) }
        let keeper = make()
        t.equal("first start: AirPods go last and the Mac's own is used", inUse ?? "", "mac")
        mics.append(usb)
        keeper.check()
        t.equal("a new USB microphone goes before AirPods", keeper.order.map(\.uid), ["mac", "usb", "pods"])
        t.equal("but doesn't take over", inUse ?? "", "mac")

        let window = t.open(KeepView(keeper: keeper, menu: {}), size: CGSize(width: 420, height: 360))
        t.press("Move USB up", in: window)
        t.equal("moving it first uses it", inUse ?? "", "usb")
        inUse = "pods"
        keeper.check()
        t.equal("a switch to AirPods is undone", inUse ?? "", "usb")
        t.check("and it says so", t.labels(in: window).contains { $0.hasPrefix("Kept USB when AirPods took over") })
        t.press("Use AirPods now", in: window)
        keeper.check()
        t.equal("Use Now uses AirPods and leaves them", inUse ?? "", "pods")
        mics = [mac, usb]; inUse = "mac"
        keeper.check()
        t.equal("until they disconnect", inUse ?? "", "usb")
        mics = [mac, usb, pods]; inUse = "pods"
        keeper.check()
        t.equal("next time they're kept away again", inUse ?? "", "usb")
        mics = [mac, pods]; inUse = "pods"
        keeper.check()
        t.equal("when the first is unplugged, the next is used", inUse ?? "", "mac")
        t.check("the unplugged one stays in the list", t.labels(in: window).contains("Not connected"))
        t.equal("the order is remembered", make().order.map(\.uid), ["usb", "mac", "pods"])
        t.press("Forget USB", in: window)
        t.equal("a missing one can be forgotten", keeper.order.map(\.uid), ["mac", "pods"])
        t.press("Keep my microphone when others connect", in: window)
        inUse = "pods"
        keeper.check()
        t.equal("switched off, it leaves everything alone", inUse ?? "", "pods")
        t.press("Keep my microphone when others connect", in: window)
        t.equal("switched on, it acts at once", inUse ?? "", "mac")
        clock += 60
        for _ in 0..<7 { inUse = "pods"; keeper.check() }
        t.check("it doesn't fight another app for ever", keeper.gaveUp && inUse == "pods")
        clock += 60
        keeper.check()
        t.check("and tries again later", !keeper.gaveUp && inUse == "mac")
        window.close()

        // The real thing: an extra input device that takes over, as headphones do.
        guard let before = Audio.current(), Audio.mics().contains(where: { $0.uid == before }) else {
            print("SKIP  the real switch: this Mac has no microphone")
            return t.finish()
        }
        let uid = "app.graftandcraft.keepmic.selftest.\(getpid())"
        var device = AudioObjectID(0)
        let made = AudioHardwareCreateAggregateDevice([
            kAudioAggregateDeviceNameKey: "KeepMic Test", kAudioAggregateDeviceUIDKey: uid, kAudioAggregateDeviceIsPrivateKey: 0,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: before]], kAudioAggregateDeviceMainSubDeviceKey: before,
        ] as CFDictionary, &device)
        defer { Audio.use(before); AudioHardwareDestroyAggregateDevice(device) }
        t.equal("makes a real extra input device", made, noErr)
        t.check("macOS lists it as a microphone", t.wait { Audio.mics().contains { $0.uid == uid } })
        store.removePersistentDomain(forName: suite)
        let real = Keeper(store: store)
        Audio.watch { real.check() }
        t.equal("the one in use comes first", real.order.first?.uid ?? "", before)
        t.check("something switches to the other one", Audio.use(uid))
        t.check("KeepMic notices", t.wait { real.lastFix != nil })
        t.check("and the Mac uses the first one again", t.wait { Audio.current() == before })
        real.useNow(uid)
        t.check("Use Now switches for real", t.wait { Audio.current() == uid })
        AudioHardwareDestroyAggregateDevice(device)
        t.check("and when it disconnects, the first one is back", t.wait { Audio.current() == before })
        return t.finish()
    }
}
