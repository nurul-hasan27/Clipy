import SwiftUI
import AppKit

/// Records a custom global shortcut by capturing the next keystroke.
struct HotkeyRecorderView: View {
    @Binding var shortcut: GlobalHotkeyManager.Shortcut
    @Binding var isRecording: Bool
    let error: String?

    var body: some View {
        HStack {
            Text(isRecording ? "Press shortcut…" : GlobalHotkeyManager.displayString(for: shortcut))
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .frame(minWidth: 120)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(isRecording ? 0.10 : 0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.15))
                )
            Button(isRecording ? "Cancel" : "Change") {
                isRecording.toggle()
            }
            if shortcut != .default {
                Button("Reset") { shortcut = .default }
            }
        }
        .background(recordingMonitor)
    }

    private var recordingMonitor: some View {
        Group {
            if isRecording {
                KeyCaptureView { event in
                    if event.keyCode == 53 { // escape cancels
                        isRecording = false
                        return
                    }
                    // Ignore bare modifier presses.
                    let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .function])
                    guard !mods.isEmpty else { return }
                    let carbonMods = GlobalHotkeyManager.carbonModifiers(from: event.modifierFlags)
                    guard carbonMods != 0 else { return }
                    shortcut = GlobalHotkeyManager.Shortcut(keyCode: UInt32(event.keyCode), modifiers: carbonMods)
                    isRecording = false
                }
            }
        }
    }
}

/// Invisible NSView that captures keyDown while recording.
private struct KeyCaptureView: NSViewRepresentable {
    let handler: (NSEvent) -> Void

    func makeNSView(context: Context) -> KeyCaptureNSView {
        let view = KeyCaptureNSView()
        view.handler = handler
        return view
    }

    func updateNSView(_ view: KeyCaptureNSView, context: Context) {
        view.handler = handler
    }
}

private final class KeyCaptureNSView: NSView {
    var handler: ((NSEvent) -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if let self, self.window?.isVisible == true {
                    self.handler?(event)
                    return nil
                }
                return event
            }
        } else if window == nil, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

/// First-launch welcome: privacy promise + accessibility explanation.
struct WelcomeView: View {
    var onGetStarted: () -> Void
    var onOpenAccessibility: () -> Void

    @State private var granted = PermissionManager.status()

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(LinearGradient(colors: [ClipyTheme.accent(for: .text).opacity(0.9), ClipyTheme.accent(for: .url).opacity(0.9)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 84, height: 84)
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 36, weight: .medium))
                        .foregroundStyle(.white)
                }
                Text("Welcome to Clipy")
                    .font(.system(size: 22, weight: .bold))
                Text("Your clipboard history stays on this Mac.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 34)
            .padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 12) {
                bullet(icon: "lock.fill", color: .green, text: "Everything is stored locally. No cloud, no accounts, no analytics.")
                bullet(icon: "doc.on.clipboard", color: ClipyTheme.accent(for: .text), text: "Copy anything — text, links, images, files — and find it again with ⌘⇧V.")
                if !granted {
                    bullet(icon: "keyboard", color: ClipyTheme.accent(for: .url), text: "To paste into other apps, macOS asks for Accessibility permission. You can grant it now or later.")
                }
            }
            .padding(.horizontal, 30)

            Spacer()

            HStack(spacing: 10) {
                if !granted {
                    Button("Open Accessibility Settings") { onOpenAccessibility() }
                }
                Button {
                    onGetStarted()
                } label: {
                    Text(granted ? "Get Started" : "Maybe Later")
                        .frame(minWidth: 110)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.bottom, 26)
        }
        .frame(width: 440, height: 400)
        .onAppear { granted = PermissionManager.status() }
    }

    private func bullet(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(color)
                .frame(width: 20, height: 20)
                .background(Circle().fill(color.opacity(0.14)))
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
