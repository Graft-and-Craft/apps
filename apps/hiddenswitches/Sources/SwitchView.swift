import SwiftUI

struct SwitchView: View {
    @ObservedObject var model: SwitchModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search, like Dock or screenshot", text: $model.search).textFieldStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(model.groups, id: \.name) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.name).font(.headline)
                            VStack(spacing: 0) {
                                ForEach(Array(group.switches.enumerated()), id: \.element.id) { i, s in
                                    if i > 0 { Divider().padding(.leading, 14) }
                                    row(s)
                                }
                            }.background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
                        }
                    }
                    if model.groups.isEmpty { Text("No switch matches \u{201C}\(model.search)\u{201D}.").foregroundStyle(.secondary) }
                }.padding(.horizontal, 20).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Text(model.problem ?? footer).foregroundStyle(model.problem == nil ? .secondary : .primary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Undo All") { model.undoAll() }.disabled(model.changed == 0).help("Puts every setting back as it was before HiddenSwitches changed it")
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    private var footer: String {
        if !model.needsLogin.isEmpty { return "Log out and in again to finish." }
        return model.changed == 0 ? "Off puts a setting back exactly as it was." : "\(model.changed) changed here"
    }

    private func row(_ s: Switch) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).fixedSize(horizontal: false, vertical: true)
                Text("\(s.detail) \(s.restart.note)").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle(s.title, isOn: Binding(get: { model.on.contains(s.id) }, set: { model.set(s, $0) })).labelsHidden().toggleStyle(MacSwitch())
        }.padding(.horizontal, 14).padding(.vertical, 11)
    }
}
