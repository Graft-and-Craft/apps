import SwiftUI

struct DiskView: View {
    @ObservedObject var list: DiskList
    let menu: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelHeader(title: "Disks", detail: list.note, menu: menu)
            if list.rows.isEmpty {
                Text(list.note == nil ? "Nothing to eject. USB sticks, external drives, disk images and network folders show here." : "Nothing else to eject.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(list.rows) { row($0) }
            if list.rows.filter({ !$0.disk.isNetwork }).count > 1 {
                Button("Eject All") { list.ejectAll() }.controlSize(.large).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(18)
        .frame(width: 400, alignment: .leading)
    }

    private func row(_ row: DiskList.Row) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(nsImage: AppShell.isDemo ? (NSImage(contentsOfFile: "/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/External.icns") ?? NSImage()) : NSWorkspace.shared.icon(forFile: row.disk.url.path))
                    .resizable().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.disk.name).font(.body.weight(.semibold)).lineLimit(1)
                    Text(status(row)).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if row.isWorking { ProgressView().controlSize(.small) }
                Button("Eject") { list.eject(row.disk) }.disabled(row.isWorking).accessibilityLabel("Eject \(row.disk.name)")
            }
            ForEach(row.users) { user($0) }
            if let problem = row.problem {
                VStack(alignment: .leading, spacing: 8) {
                    Text(problem).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Button("Force Eject…") {
                        if AppShell.confirm("Eject \(row.disk.name) while it's in use?", "Anything not saved to it yet is lost, and a file being written can be damaged.", button: "Force Eject") {
                            list.eject(row.disk, force: true)
                        }
                    }
                }.padding(.leading, 46)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
    }

    private func status(_ row: DiskList.Row) -> String {
        if row.isWorking { return "Ejecting…" }
        if !row.users.isEmpty { return row.users.count == 1 ? "1 program is using it" : "\(row.users.count) programs are using it" }
        guard let free = row.disk.free, let size = row.disk.size, size > 0 else { return "Ready to eject" }
        return "\(byteText(free)) free of \(byteText(size))"
    }

    private func user(_ user: DiskUser) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: Processes.icon(user.owner.bundle)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(user.title).lineLimit(1)
                Text(place(user)).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).help(user.places.joined(separator: "\n"))
            }
            Spacer(minLength: 8)
            if list.asked.contains(user.pid) {
                Button("Force Quit") {
                    if AppShell.confirm("Force \(user.title) to quit?", "It hasn't quit yet. It may be asking whether to save something: look at its window first.", button: "Force Quit") { list.forceQuit(user) }
                }.controlSize(.small)
            } else {
                Button(user.isShell ? "Close Shell" : "Quit") { list.quit(user) }.controlSize(.small)
                    .accessibilityLabel(user.isShell ? "Close the shell in \(user.title)" : "Quit \(user.title)")
            }
        }
        .padding(.leading, 46)
    }

    private func place(_ user: DiskUser) -> String {
        guard let first = user.places.first else { return "Has this disk open" }
        if user.isShell { return "Is in \(first)" }
        return user.places.count == 1 ? "Has \(first) open" : "Has \(first) and \(user.places.count - 1) more open"
    }
}
