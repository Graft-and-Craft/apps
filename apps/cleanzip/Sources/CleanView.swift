import SwiftUI

struct CleanView: View {
    @ObservedObject var model: CleanModel
    let choose: () -> Void
    let chooseFolder: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Image(systemName: "doc.zipper").font(.system(size: 34, weight: .light))
                Text("Drop files, folders or a zip here").font(.title3.weight(.semibold))
                Text("Files and folders become a zip without the Mac-only files. A zip gets a clean copy.").foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Choose Files…", action: choose)
                    Button("Clean a Folder or Disk…", action: chooseFolder)
                }.controlSize(.large).padding(.top, 6)
            }
            .padding(.vertical, 26).padding(.horizontal, 20).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.18), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            if let title = model.working {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).lineLimit(1).truncationMode(.middle)
                        if model.progress > 0 { ProgressView(value: min(1, model.progress)) } else { ProgressView().controlSize(.small) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Button("Stop") { model.stop() }
                }.card()
            }
            if let f = model.found {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(f.folder.lastPathComponent) has \(f.files.count) Mac-only file\(f.files.count == 1 ? "" : "s")").fontWeight(.semibold)
                    Text(f.files.prefix(4).map { $0.path.replacingOccurrences(of: f.folder.path + "/", with: "") }.joined(separator: "\n") + (f.files.count > 4 ? "\nand \(f.files.count - 4) more" : ""))
                        .font(.callout).foregroundStyle(.secondary).lineLimit(6)
                    Text("Deleting them also removes Finder's saved window layout and colored tags kept in them. Your files stay.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack { Button("Delete \(f.files.count) File\(f.files.count == 1 ? "" : "s")") { model.removeFound() }.buttonStyle(.borderedProminent); Button("Cancel") { model.found = nil } }
                }.card()
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.lines) { line in
                        HStack(spacing: 12) {
                            if let url = line.url { Image(nsImage: AppShell.isDemo ? NSWorkspace.shared.icon(for: .zip) : NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 32, height: 32) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                Text(line.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            if let url = line.url { Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.accessibilityLabel("Show \(line.title) in Finder") }
                        }.card()
                    }
                }
            }
        }
        .padding(20)
        .onFiles { model.drop($0) }
    }
}

private extension View {
    func card() -> some View { padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05))) }
}
