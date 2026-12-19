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
    var holdToSkipDuration: TimeInterval = 3.0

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
        .environment(\.colorScheme, .dark)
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

                HoldToSkipButton(
                    accent: accent,
                    holdDuration: holdToSkipDuration,
                    onSkipBreak: onSkipBreak
                )
            }

        case .hardcore:
            Text("Hardcore mode · Complete your break")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.48))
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

struct HoldToSkipButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let accent: Color
    var holdDuration: TimeInterval = 3.0
    let onSkipBreak: () -> Void

    @State private var holdProgress: CGFloat = 0
    @State private var isHoldingSkip = false
    @State private var holdTask: Task<Void, Never>?

    private var currentTitle: String {
        isHoldingSkip ? "Keep holding..." : "Hold 3s to Skip"
    }

    var body: some View {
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

            Text(currentTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
        }
        .frame(width: 170, height: 38)
        .accessibilityHidden(true)
        .overlay(
            HoldPressCaptureView(
                title: currentTitle,
                onPressChanged: { pressing in
                    if pressing {
                        startHoldToSkip()
                    } else {
                        cancelHoldToSkip()
                    }
                },
                onAccessibilityActivate: onSkipBreak
            )
        )
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
        }
    }

    private func startHoldToSkip() {
        guard !isHoldingSkip else { return }
        isHoldingSkip = true
        holdProgress = 0
        holdTask?.cancel()
        let duration = max(0.05, holdDuration)
        holdTask = Task { @MainActor in
            let clock = ContinuousClock()
            let start = clock.now
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(33))
                } catch {
                    return
                }
                let elapsed = start.duration(to: clock.now)
                let elapsedSeconds = Double(elapsed.components.seconds)
                    + Double(elapsed.components.attoseconds) / 1e18
                let progress = min(1.0, max(0.0, elapsedSeconds / duration))
                holdProgress = CGFloat(progress)
                if progress >= 1.0 {
                    isHoldingSkip = false
                    holdTask = nil
                    onSkipBreak()
                    return
                }
            }
        }
    }

    private func cancelHoldToSkip() {
        holdTask?.cancel()
        holdTask = nil
        guard isHoldingSkip || holdProgress > 0 else { return }
        isHoldingSkip = false
        if reduceMotion {
            holdProgress = 0
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                holdProgress = 0
            }
        }
    }
}

private struct HoldPressCaptureView: NSViewRepresentable {
    let title: String
    let onPressChanged: (Bool) -> Void
    let onAccessibilityActivate: () -> Void

    func makeNSView(context: Context) -> PressCaptureNSView {
        let view = PressCaptureNSView()
        view.buttonTitle = title
        view.onPressChanged = onPressChanged
        view.onAccessibilityActivate = onAccessibilityActivate
        return view
    }

    func updateNSView(_ nsView: PressCaptureNSView, context: Context) {
        nsView.buttonTitle = title
        nsView.onPressChanged = onPressChanged
        nsView.onAccessibilityActivate = onAccessibilityActivate
    }

    final class PressCaptureNSView: NSView {
        var buttonTitle: String = "Hold 3s to Skip"
        var onPressChanged: ((Bool) -> Void)?
        var onAccessibilityActivate: (() -> Void)?
        private var isPressing = false
        nonisolated(unsafe) private var mouseUpMonitor: Any?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryClick)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        deinit {
            if let mouseUpMonitor {
                NSEvent.removeMonitor(mouseUpMonitor)
            }
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            frame.contains(point) ? self : nil
        }

        override func mouseDown(with event: NSEvent) {
            guard !isPressing else { return }
            isPressing = true
            removeMouseUpMonitor()
            mouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] upEvent in
                self?.endPress()
                return upEvent
            }
            onPressChanged?(true)
        }

        override func mouseDragged(with event: NSEvent) {
            guard isPressing else { return }
            let localPoint = convert(event.locationInWindow, from: nil)
            if !bounds.insetBy(dx: -24, dy: -24).contains(localPoint) {
                endPress()
            }
        }

        override func mouseUp(with event: NSEvent) {
            endPress()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                endPress()
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityLabel() -> String? { "Skip break" }
        override func accessibilityTitle() -> String? { buttonTitle }
        override func accessibilityHelp() -> String? {
            "Hold for 3 seconds or activate with VoiceOver to skip break"
        }
        override func accessibilityPerformPress() -> Bool {
            onAccessibilityActivate?()
            return true
        }

        private func endPress() {
            removeMouseUpMonitor()
            guard isPressing else { return }
            isPressing = false
            onPressChanged?(false)
        }

        private func removeMouseUpMonitor() {
            if let monitor = mouseUpMonitor {
                NSEvent.removeMonitor(monitor)
                mouseUpMonitor = nil
            }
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
        .environment(\.colorScheme, .dark)
    }
}
