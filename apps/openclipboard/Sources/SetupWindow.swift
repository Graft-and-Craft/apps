import AppKit
import SwiftUI

/// The first-run window: says how to use the app and walks the user through
/// switching on Accessibility, which auto-paste needs.
///
/// It never asks the user to add the app to the list by hand. Calling
/// `AXIsProcessTrusted()` is enough for macOS to list the app there, switched
/// off, so the only step is flipping that switch. The window checks once a
/// second and turns green by itself when it is on.
@MainActor
final class SetupWindowController: NSObject, NSWindowDelegate {
    /// Set when the user picks "Use without auto-paste"; stops the window opening at launch.
    static let skipKey = "skipAutoPasteSetup"

    private let model = SetupModel()
    private var window: NSWindow?
    private var timer: Timer?

    /// Opens the window if auto-paste is off and the user hasn't opted out.
    /// - Returns: whether the window was opened.
    func showIfNeeded() -> Bool {
        guard !Paster.isTrusted, !UserDefaults.standard.bool(forKey: Self.skipKey) else { return false }
        show()
        return true
    }

    func show() {
        model.isTrusted = Paster.isTrusted  // also lists the app in Accessibility settings
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        startPolling()
    }

    private func makeWindow() -> NSWindow {
        let view = SetupView(
            model: model,
            openSettings: { Paster.openAccessibilitySettings() },
            resetPermission: { [weak self] in self?.resetPermission() },
            notNow: { [weak self] in self?.window?.close() },
            skip: { [weak self] in
                UserDefaults.standard.set(true, forKey: Self.skipKey)
                self?.window?.close()
            })
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "OpenClipboard"
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.delegate = self
        return window
    }

    /// Fixes a stale entry: one switched on for an older build, which macOS no
    /// longer matches to this one. Deletes the entry, lets macOS list the app
    /// again, and reopens the settings page.
    private func resetPermission() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", bundleID]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            NSLog("OpenClipboard: tccutil reset failed: \(error)")
            model.resetFailed = true
            return
        }
        model.resetFailed = process.terminationStatus != 0
        model.didReset = !model.resetFailed
        model.isTrusted = Paster.isTrusted  // lists the app again, switched off
        Paster.openAccessibilitySettings()
    }

    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        let trusted = Paster.isTrusted
        guard trusted != model.isTrusted else { return }
        model.isTrusted = trusted
        guard trusted else { return }
        // Bring the window back over System Settings so the user sees it worked.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.window?.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }
}

@MainActor
final class SetupModel: ObservableObject {
    @Published var isTrusted = false
    @Published var didReset = false
    @Published var resetFailed = false
}

private struct SetupView: View {
    @ObservedObject var model: SetupModel
    let openSettings: () -> Void
    let resetPermission: () -> Void
    let notNow: () -> Void
    let skip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("OpenClipboard is running").font(.title2.bold())
                    Text("Press \(ShortcutStore.shared.current.label) anywhere to see your recent copies.")
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Text("Turn on auto-paste").font(.headline)
            Text("To paste the copy you pick straight into the app you're using, macOS needs your OK under Accessibility. OpenClipboard only uses it to press ⌘V for you.")
                .fixedSize(horizontal: false, vertical: true)

            if model.isTrusted {
                Label("Auto-paste is on. You're all set.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1.  Click **Open Settings**. It goes straight to the Accessibility list.")
                    Text("2.  Find **OpenClipboard** in the list and switch it on.")
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for the switch… this window updates by itself.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }

                HStack {
                    Button("Use without auto-paste", action: skip)
                        .help("Picking a copy puts it on the clipboard; you press ⌘V yourself.")
                    Spacer()
                    Button("Not now", action: notNow)
                    Button("Open Settings", action: openSettings)
                        .keyboardShortcut(.defaultAction)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("Already switched on, but still waiting?").foregroundStyle(.secondary)
                        Button("Reset the permission", action: resetPermission).buttonStyle(.link)
                    }
                    if model.didReset {
                        Text("Reset. Switch OpenClipboard on again in the list.").foregroundStyle(.secondary)
                    }
                    if model.resetFailed {
                        Text("Reset didn't work. Remove OpenClipboard from the list with −, then reopen this app.")
                            .foregroundStyle(.red)
                    }
                }
                .font(.callout)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
