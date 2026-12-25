import SwiftUI

struct KeepView: View {
    @ObservedObject var keeper: Keeper
    let menu: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelHeader(title: "Microphone", detail: status, menu: menu)
            HStack {
                Text("Keep my microphone when others connect").accessibilityHidden(true)
                Spacer()
                Toggle("Keep my microphone when others connect", isOn: $keeper.isOn).labelsHidden().toggleStyle(MacSwitch())
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(keeper.isOn ? "Your Mac uses the first one that's connected" : "Your microphones").font(.callout).foregroundStyle(.secondary)
                ForEach(Array(keeper.order.enumerated()), id: \.element.uid) { i, mic in row(i, mic) }
                if keeper.order.isEmpty { Text("No microphone is connected.").foregroundStyle(.secondary) }
            }
            if keeper.order.contains(where: \.isBluetooth) {
                Text("Bluetooth headphones play music in full quality only while their own microphone is off.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 420, alignment: .leading)
    }

    private var status: String {
        if keeper.gaveUp { return "Another app keeps changing the microphone, so KeepMic stopped. Turn the switch off and on to try again." }
        if let now = keeper.forNow { return "Using \(keeper.name(now)) until it disconnects." }
        if keeper.isOn, let fix = keeper.lastFix { return "Kept \(keeper.name(keeper.current)) when \(fix.from) took over at \(fix.at.formatted(date: .omitted, time: .shortened))." }
        return "In use: \(keeper.name(keeper.current))"
    }

    private func row(_ i: Int, _ mic: Mic) -> some View {
        let isHere = keeper.connected.contains(mic.uid), inUse = keeper.current == mic.uid
        return HStack(spacing: 10) {
            Text("\(i + 1)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 16)
            Image(systemName: mic.isBluetooth ? "headphones" : mic.isBuiltIn ? "laptopcomputer" : "mic").frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(mic.name).fontWeight(inUse ? .semibold : .regular).lineLimit(1)
                if inUse || !isHere { Text(inUse ? "In use" : "Not connected").font(.caption).foregroundStyle(.secondary) }
            }.opacity(isHere ? 1 : 0.6)
            Spacer(minLength: 6)
            if isHere, !inUse { Button("Use Now") { keeper.useNow(mic.uid) }.controlSize(.small).help("Use it until it disconnects").accessibilityLabel("Use \(mic.name) now") }
            if !isHere { icon("xmark", "Forget \(mic.name)") { keeper.forget(mic.uid) } }
            icon("arrow.up", "Move \(mic.name) up") { keeper.move(mic.uid, by: -1) }.disabled(i == 0)
            icon("arrow.down", "Move \(mic.name) down") { keeper.move(mic.uid, by: 1) }.disabled(i == keeper.order.count - 1)
        }
        .padding(.horizontal, 10).frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(inUse ? 0.1 : 0.05)))
    }

    private func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 20, height: 22).contentShape(Rectangle()) }.buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }
}
