import SwiftUI

struct BreakOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var timerViewModel: TimerViewModel
    @State var overlayState: BreakOverlayState
    let onSnooze: () -> Void
    let onSkipBreak: () -> Void
    let onStartNextFocus: () -> Void
    let onStopCycle: () -> Void
    let onDismiss: () -> Void

    @State private var holdProgress: CGFloat = 0
    @State private var isHoldingSkip = false
    @State private var holdTask: Task<Void, Never>?

    private var displayedSessionType: SessionType {
        overlayState.isPreview ? .shortBreak : timerViewModel.currentSessionType
    }

    private var accent: Color {
        FocusBarTheme.accent(for: displayedSessionType)
    }

    private var displayedTime: String {
        overlayState.isPreview ? overlayState.previewFormattedTime : timerViewModel.formattedTime
    }

    private var displayedProgress: Double {
        overlayState.isPreview ? overlayState.previewProgress : timerViewModel.sessionProgress
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .overlay(Color.black.opacity(0.55).ignoresSafeArea())

            VStack(spacing: 24) {
                if overlayState.isPreview {
                    HStack(spacing: 8) {
                        Text("PREVIEW MODE · ESC TO CLOSE")
                            .font(.caption2.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(.white.opacity(0.75))
                        Button("Close Preview") {
                            onDismiss()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                if case .completed(let remaining) = overlayState.phase {
                    completedContent(autoDismissSeconds: remaining)
                } else {
                    activeBreakContent
                }
            }
            .padding(44)
            .frame(minWidth: 440)
            .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
        }
    }

    private var activeBreakContent: some View {
        VStack(spacing: 22) {
            HStack(spacing: 8) {
                Circle()
                    .fill(accent)
                    .frame(width: 8, height: 8)
                Text(displayedSessionType.displayName.uppercased())
                    .font(.caption.weight(.bold))
                    .tracking(1.6)
                    .foregroundStyle(accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(accent.opacity(0.16), in: Capsule())

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.10), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: CGFloat(1.0 - displayedProgress))
                    .stroke(accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.4), value: displayedProgress)

                Text(displayedTime)
                    .font(.system(size: 62, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .frame(width: 220, height: 220)

            Text(overlayState.physicalCue)
                .font(.title3.weight(.medium))
                .foregroundStyle(.white.opacity(0.84))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            if overlayState.isBreathingGuideEnabled {
                BreakBreathingCueView(accent: accent)
            }

            xpRecapBadge

            strictnessControls
                .padding(.top, 4)
        }
    }

    private var xpRecapBadge: some View {
        let gvm = timerViewModel.gamificationViewModel
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                if overlayState.earnedXP > 0 {
                    Text("+\(overlayState.earnedXP) XP")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(accent.opacity(0.18), in: Capsule())
                }
                Text("Lv.\(gvm.currentLevel) \(gvm.levelTitle)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                if gvm.currentStreak > 0 {
                    Text("· \(gvm.currentStreak)d streak")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                    if geo.size.width > 0 {
                        let clampedXP = min(max(gvm.xpProgress, 0), 1)
                        Capsule()
                            .fill(accent)
                            .frame(width: min(geo.size.width, max(6, geo.size.width * clampedXP)))
                    }
                }
            }
            .frame(width: 240, height: 5)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var strictnessControls: some View {
        switch overlayState.strictness {
        case .soft:
            HStack(spacing: 12) {
                Button("Dismiss (Esc)") {
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button("Skip Break") {
                    onSkipBreak()
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .controlSize(.large)
            }

        case .friction:
            HStack(spacing: 12) {
                if overlayState.canSnooze {
                    Button("Snooze +5m") {
                        onSnooze()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }

                holdToSkipButton
            }

        case .hardcore:
            Text("Hardcore mode · Complete your break")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.48))
        }
    }

    private var holdToSkipButton: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.12))
            GeometryReader { geo in
                if geo.size.width > 0 {
                    let clampedHold = min(max(holdProgress, 0), 1)
                    Capsule()
                        .fill(accent.opacity(0.75))
                        .frame(width: min(geo.size.width, max(0, geo.size.width * clampedHold)))
                }
            }
            .clipShape(Capsule())

            Text(isHoldingSkip ? "Keep holding..." : "Hold 3s to Skip")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
        }
        .frame(width: 170, height: 38)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    startHoldToSkip()
                }
                .onEnded { _ in
                    cancelHoldToSkip()
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Skip break")
        .accessibilityHint("Hold for 3 seconds or activate with VoiceOver to skip break")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onSkipBreak()
        }
    }

    private func startHoldToSkip() {
        guard !isHoldingSkip else { return }
        isHoldingSkip = true
        holdProgress = 0
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            let stepMs: UInt64 = 50
            let totalSteps = 60 // 3.0s
            for step in 1...totalSteps {
                try? await Task.sleep(for: .milliseconds(stepMs))
                guard !Task.isCancelled else { return }
                holdProgress = CGFloat(step) / CGFloat(totalSteps)
            }
            guard !Task.isCancelled else { return }
            isHoldingSkip = false
            onSkipBreak()
        }
    }

    private func cancelHoldToSkip() {
        holdTask?.cancel()
        holdTask = nil
        isHoldingSkip = false
        if reduceMotion {
            holdProgress = 0
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                holdProgress = 0
            }
        }
    }

    private func completedContent(autoDismissSeconds: Int) -> some View {
        let countdownLabel = overlayState.autoStartNextOnComplete
            ? "Starting Focus in \(autoDismissSeconds)s"
            : "Closing in \(autoDismissSeconds)s"

        return VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(accent)

            Text("Break Complete")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            Text("Ready for your next focus block.")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.76))

            HStack(spacing: 12) {
                if overlayState.autoStartNextOnComplete {
                    Button("Stop") {
                        onStopCycle()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button("Start Now") {
                        onStartNextFocus()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(FocusBarTheme.focusAccent)
                    .controlSize(.large)
                } else {
                    Button("Dismiss") {
                        onDismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button("Start Next Focus") {
                        onStartNextFocus()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(FocusBarTheme.focusAccent)
                    .controlSize(.large)
                }
            }
            .padding(.top, 4)

            Text(countdownLabel)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}

private struct BreakBreathingCueView: View {
    let accent: Color
    private static let phases = ["Inhale · 4s", "Hold · 4s", "Exhale · 4s", "Rest · 4s"]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 4.0)) { context in
            let idx = Int(context.date.timeIntervalSince1970 / 4.0) % Self.phases.count
            HStack(spacing: 8) {
                Image(systemName: "wind")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                Text(Self.phases[idx])
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))
                    .monospacedDigit()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.08), in: Capsule())
        }
    }
}

struct SecondaryBreakOverlayView: View {
    @State var timerViewModel: TimerViewModel
    @State var overlayState: BreakOverlayState

    private var displayedSessionType: SessionType {
        overlayState.isPreview ? .shortBreak : timerViewModel.currentSessionType
    }

    private var accent: Color {
        FocusBarTheme.accent(for: displayedSessionType)
    }

    private var displayedTime: String {
        overlayState.isPreview ? overlayState.previewFormattedTime : timerViewModel.formattedTime
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .overlay(Color.black.opacity(0.62).ignoresSafeArea())

            VStack(spacing: 16) {
                Text(displayedSessionType.displayName.uppercased())
                    .font(.caption.weight(.bold))
                    .tracking(1.6)
                    .foregroundStyle(accent)

                if case .completed(let remaining) = overlayState.phase {
                    Text("Break Complete")
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    if overlayState.autoStartNextOnComplete {
                        Text("Starting Focus in \(remaining)s")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.7))
                    }
                } else {
                    Text(displayedTime)
                        .font(.system(size: 64, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(overlayState.isPreview ? "Preview Mode" : "Break in progress")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
