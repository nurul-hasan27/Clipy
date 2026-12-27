import SwiftUI
import AppKit

/// Shows the global shortcut; click it, then press a new combination.
struct HotkeyRecorderView: View {
    @Binding var shortcut: GlobalHotkeyManager.Shortcut
    @Binding var isRecording: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 10) {
            Button { isRecording.toggle() } label: {
                Text(isRecording ? "Press keys" : GlobalHotkeyManager.displayString(for: shortcut))
                    .font(.system(size: 15, weight: .semibold))
                    .kerning(isRecording ? 0 : 1)
                    .foregroundStyle(isRecording ? .white : colorScheme.palette.ink)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 112)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 10, style: .circular)
                        .fill(isRecording ? colorScheme.palette.accent : colorScheme.palette.button))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isRecording ? "Press the new shortcut" : "Change the shortcut")
            .accessibilityValue(GlobalHotkeyManager.displayString(for: shortcut))
            Button("Reset") {
                shortcut = .default
                isRecording = false
            }
            .buttonStyle(PillButtonStyle())
        }
        .background {
            if isRecording { KeyCaptureView(handler: capture) }
        }
        .onDisappear { isRecording = false }
    }

    private func capture(_ event: NSEvent) {
        if event.keyCode == 53 { // escape cancels
            isRecording = false
            return
        }
        // A global shortcut needs at least one real modifier beyond Shift.
        let modifiers = GlobalHotkeyManager.carbonModifiers(from: event.modifierFlags)
        guard !event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return }
        shortcut = GlobalHotkeyManager.Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers)
        isRecording = false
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
