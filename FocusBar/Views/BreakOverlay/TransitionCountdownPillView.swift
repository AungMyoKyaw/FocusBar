import SwiftUI

struct TransitionCountdownPillView: View {
    @State var timerViewModel: TimerViewModel
    @State var overlayState: BreakOverlayState
    let onStartNow: () -> Void
    let onSnooze: (() -> Void)?
    let onStop: () -> Void

    private var accent: Color {
        if case .focusCountdown = overlayState.phase {
            return FocusBarTheme.focusAccent
        }
        return FocusBarTheme.accent(for: timerViewModel.currentSessionType)
    }

    private var countdownText: String {
        switch overlayState.phase {
        case .warning(let sec):
            return "Starting Break in \(sec)s"
        case .focusCountdown(let sec):
            return "Starting Focus in \(sec)s"
        case .active, .completed:
            return "Starting soon"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(accent)
                .frame(width: 8, height: 8)

            Text(countdownText)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(.white)

            Spacer(minLength: 4)

            if case .warning = overlayState.phase, overlayState.canSnooze, let onSnooze {
                Button("+5m") {
                    onSnooze()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.12), in: Capsule())
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Snooze break 5 minutes")
            }

            Button("Stop") {
                onStop()
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.12), in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Stop cycle")
            .accessibilityHint("Cancels the countdown and returns to idle Focus")

            Button("Start Now") {
                onStartNow()
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(accent, in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Start now")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(width: 396, height: 54)
        .background(
            Capsule()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
        )
    }
}
