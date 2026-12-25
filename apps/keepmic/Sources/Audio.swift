import CoreAudio
import Foundation

/// A microphone, as macOS lists it.
struct Mic: Codable, Equatable, Identifiable {
    let uid: String
    var name: String
    var isBluetooth: Bool
    var isBuiltIn: Bool
    var id: String { uid }
}

/// The calls System Settings uses for sound. None of them listens to the microphone,
/// so macOS doesn't ask for permission.
enum Audio {
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func value<T: BitwiseCopyable>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ start: T) -> T? {
        var a = address(selector), size = UInt32(MemoryLayout<T>.size), out = start
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &out) == noErr ? out : nil
    }

    private static func text(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var a = address(selector), size = UInt32(MemoryLayout<CFString?>.size), out: Unmanaged<CFString>?
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &out) == noErr ? out?.takeRetainedValue() as String? : nil
    }

    private static func devices() -> [AudioObjectID] {
        var a = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func hasInput(_ id: AudioObjectID) -> Bool {
        var a = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr && size > 0
    }

    /// Every microphone connected now.
    static func mics() -> [Mic] {
        devices().filter(hasInput).compactMap { id in
            guard let uid = text(id, kAudioDevicePropertyDeviceUID), let name = text(id, kAudioObjectPropertyName),
                  value(id, kAudioDevicePropertyIsHidden, UInt32(0)) != 1 else { return nil }
            let kind = value(id, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0
            return Mic(uid: uid, name: name, isBluetooth: [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(kind),
                       isBuiltIn: kind == kAudioDeviceTransportTypeBuiltIn)
        }
    }

    static func current() -> String? {
        value(system, kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)).flatMap { text($0, kAudioDevicePropertyDeviceUID) }
    }

    @discardableResult
    static func use(_ uid: String) -> Bool {
        guard var id = devices().first(where: { text($0, kAudioDevicePropertyDeviceUID) == uid }) else { return false }
        var a = address(kAudioHardwarePropertyDefaultInputDevice)
        return AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id) == noErr
    }

    /// Calls back when a microphone comes or goes, or the one in use changes. Costs nothing in between.
    static func watch(_ changed: @escaping @MainActor () -> Void) {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var a = address(selector)
            AudioObjectAddPropertyListenerBlock(system, &a, .main) { _, _ in MainActor.assumeIsolated { changed() } }
        }
    }
}
