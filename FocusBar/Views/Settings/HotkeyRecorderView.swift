import SwiftUI
import AppKit
import Carbon.HIToolbox

extension Notification.Name {
    static let focusBarHotkeyRecorderDidBegin = Notification.Name("focusBar.hotkeyRecorderDidBegin")
}

struct HotkeyRecorderRow: View {
    let title: String
    @Binding var binding: HotkeyBinding
    let onChanged: () -> Void

    @State private var recorderID = UUID()
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? "Press shortcut..." : binding.displayString)
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(isRecording ? FocusBarTheme.focusAccent : .primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        isRecording ? FocusBarTheme.focusAccent.opacity(0.14) : Color.primary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title) shortcut: \(binding.displayString)")
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusBarHotkeyRecorderDidBegin)) { notification in
            guard let activeID = notification.object as? UUID, activeID != recorderID else { return }
            stopRecording()
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        NotificationCenter.default.post(name: .focusBarHotkeyRecorderDidBegin, object: recorderID)
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            var carbonMods: UInt32 = 0
            if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }
            if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
            if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }
            if flags.contains(.control) { carbonMods |= UInt32(controlKey) }

            // Require at least one modifier key so normal typing isn't captured as a global hotkey
            guard carbonMods != 0 else { return nil }
            binding = HotkeyBinding(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            stopRecording()
            onChanged()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        isRecording = false
    }
}
