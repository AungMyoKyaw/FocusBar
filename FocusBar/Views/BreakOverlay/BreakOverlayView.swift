import SwiftUI
import AppKit

private final class BreakOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@Observable
final class BreakOverlayState {
    enum Phase: Equatable {
        case warning(Int)
        case focusCountdown(Int)
        case active
        case completed(Int)
    }

    var phase: Phase = .active
    var strictness: BreakOverlayStrictness = .friction
    var canSnooze: Bool = true
    var autoStartNextOnComplete: Bool = false
    var earnedXP: Int = 0
    var physicalCue: String = "Look 20ft away · Stand up · Breathe"
    var isBreathingGuideEnabled: Bool = true
    var isPreview: Bool = false
    var previewRemainingSeconds: Int = 300
    var previewTotalSeconds: Int = 300

    var previewFormattedTime: String {
        let minutes = max(0, previewRemainingSeconds) / 60
        let seconds = max(0, previewRemainingSeconds) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var previewProgress: Double {
        guard previewTotalSeconds > 0 else { return 0 }
        let ratio = 1.0 - (Double(previewRemainingSeconds) / Double(previewTotalSeconds))
        return min(max(ratio, 0), 1)
    }
}

@MainActor
final class BreakOverlayController {
    private var warningPanel: NSPanel?
    private var overlayWindows: [NSWindow] = []
    @ObservationIgnored nonisolated(unsafe) private var countdownTimer: Timer?
    @ObservationIgnored nonisolated(unsafe) private var snoozeTimer: Timer?
    @ObservationIgnored nonisolated(unsafe) private var keyMonitor: Any?
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?
    private weak var activeViewModel: TimerViewModel?

    private(set) var isOverlayActive = false
    private(set) var isTransitionCountdownActive = false
    private(set) var snoozesUsedThisSession = 0
    private var completionRemainingSeconds = 0
    private var transitionRemainingSeconds = 0

    let state = BreakOverlayState()
    private let callSuppression: CallSuppressionChecking
    private let defaults: UserDefaults

    private static let physicalCues = [
        "Look 20ft away · Relax your shoulders",
        "Stand up · Stretch your back and neck",
        "Step away from the screen · Hydrate",
        "Breathe slowly · Rest your eyes"
    ]

    init(
        callSuppression: CallSuppressionChecking? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.callSuppression = callSuppression ?? CallSuppressionService()
        self.defaults = defaults
        self.screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isOverlayActive, let vm = self.activeViewModel else { return }
                self.presentWindows(viewModel: vm)
            }
        }
    }

    deinit {
        countdownTimer?.invalidate()
        snoozeTimer?.invalidate()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    var currentStrictness: BreakOverlayStrictness {
        let raw = defaults.string(forKey: UserDefaultsKeys.breakOverlayStrictness) ?? BreakOverlayStrictness.friction.rawValue
        return BreakOverlayStrictness(rawValue: raw) ?? .friction
    }

    var warningSeconds: Int {
        if let stored = defaults.object(forKey: UserDefaultsKeys.breakOverlayWarningSeconds) as? Int {
            return max(0, stored)
        }
        return 10
    }

    var suppressInCalls: Bool {
        if let stored = defaults.object(forKey: UserDefaultsKeys.breakOverlaySuppressInCalls) as? Bool {
            return stored
        }
        return true
    }

    @discardableResult
    func triggerBreakAfterFocus(viewModel: TimerViewModel) -> Bool {
        cancelPending()
        snoozesUsedThisSession = 0

        if suppressInCalls && callSuppression.isCallOrScreenShareActive() {
            LoggingService.logInfo("Break overlay suppressed due to active call or screen sharing", category: .timer)
            return false
        }

        triggerTransitionCountdown(
            for: viewModel.currentSessionType,
            viewModel: viewModel,
            presentOverlayOnComplete: true
        )
        return true
    }

    func triggerTransitionCountdown(
        for targetType: SessionType,
        viewModel: TimerViewModel,
        presentOverlayOnComplete: Bool
    ) {
        cancelTransitionPill()

        let delay = warningSeconds
        if delay <= 0 {
            if presentOverlayOnComplete && targetType != .pomodoro {
                presentFullScreenOverlay(viewModel: viewModel, autoStarted: true)
            } else {
                viewModel.startFocus(suppressBreakOverlay: targetType != .pomodoro, autoStarted: true)
            }
            return
        }

        showTransitionCountdownPill(
            for: targetType,
            seconds: delay,
            viewModel: viewModel,
            presentOverlayOnComplete: presentOverlayOnComplete
        )
    }

    func presentPreviewOverlay(viewModel: TimerViewModel) {
        closeWarningPanel()
        countdownTimer?.invalidate()
        countdownTimer = nil

        let shortMinutes = defaults.integer(forKey: UserDefaultsKeys.shortBreakDuration)
        let total = max(1, shortMinutes > 0 ? shortMinutes : Constants.defaultShortBreakDuration) * 60

        isOverlayActive = true
        state.isBreathingGuideEnabled = defaults.object(forKey: UserDefaultsKeys.breakBreathingGuideEnabled) as? Bool ?? true
        state.isPreview = true
        state.previewTotalSeconds = total
        state.previewRemainingSeconds = total
        state.phase = .active
        state.strictness = currentStrictness
        state.canSnooze = true
        state.earnedXP = max(25, viewModel.gamificationViewModel.lastEarnedXP)
        state.physicalCue = Self.physicalCues.randomElement() ?? Self.physicalCues[0]

        presentWindows(viewModel: viewModel)

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isOverlayActive, self.state.isPreview else { return }
                if self.state.previewRemainingSeconds > 1 {
                    self.state.previewRemainingSeconds -= 1
                } else {
                    self.state.previewRemainingSeconds = 0
                    self.showBreakComplete(viewModel: viewModel)
                }
            }
        }
    }

    func presentFullScreenOverlay(viewModel: TimerViewModel, autoStarted: Bool = false) {
        closeWarningPanel()
        countdownTimer?.invalidate()
        countdownTimer = nil

        if viewModel.timerState != .running {
            viewModel.startFocus(suppressBreakOverlay: true, autoStarted: autoStarted)
        }

        isOverlayActive = true
        state.isBreathingGuideEnabled = defaults.object(forKey: UserDefaultsKeys.breakBreathingGuideEnabled) as? Bool ?? true
        state.isPreview = false
        state.autoStartNextOnComplete = false
        state.phase = .active
        state.strictness = currentStrictness
        state.canSnooze = snoozesUsedThisSession < 1
        state.earnedXP = viewModel.gamificationViewModel.lastEarnedXP
        state.physicalCue = Self.physicalCues.randomElement() ?? Self.physicalCues[0]

        presentWindows(viewModel: viewModel)
    }

    private func presentWindows(viewModel: TimerViewModel) {
        activeViewModel = viewModel
        closeOverlayWindows()

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let isPrimary = (screen == primaryScreen)
            let rootView: AnyView
            if isPrimary {
                rootView = AnyView(
                    BreakOverlayView(
                        timerViewModel: viewModel,
                        overlayState: state,
                        onSnooze: { [weak self] in
                            guard let self else { return }
                            if self.state.isPreview {
                                self.dismiss()
                            } else {
                                self.snoozeBreak(viewModel: viewModel)
                            }
                        },
                        onSkipBreak: { [weak self] in
                            guard let self else { return }
                            let wasPreview = self.state.isPreview
                            self.dismiss()
                            if !wasPreview {
                                viewModel.skip()
                            }
                        },
                        onStartNextFocus: { [weak self] in
                            guard let self else { return }
                            let wasPreview = self.state.isPreview
                            self.dismiss()
                            if !wasPreview {
                                viewModel.startFocus(autoStarted: false)
                            }
                        },
                        onStopCycle: { [weak self] in
                            guard let self else { return }
                            if self.state.isPreview {
                                self.dismiss()
                            } else {
                                viewModel.stopCycle()
                            }
                        },
                        onDismiss: { [weak self] in
                            self?.dismiss()
                        }
                    )
                )
            } else {
                rootView = AnyView(
                    SecondaryBreakOverlayView(
                        timerViewModel: viewModel,
                        overlayState: state
                    )
                )
            }

            let hosting = NSHostingController(rootView: rootView)
            hosting.sizingOptions = []
            let window = BreakOverlayWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentViewController = hosting
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.ignoresMouseEvents = false
            window.setFrame(screen.frame, display: true)

            if isPrimary {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
            window.orderFrontRegardless()
            overlayWindows.append(window)
        }

        installKeyMonitor(viewModel: viewModel)
    }

    @discardableResult
    func snoozeBreak(viewModel: TimerViewModel) -> Bool {
        guard snoozesUsedThisSession < 1 else { return false }
        snoozesUsedThisSession += 1
        state.canSnooze = false

        closeWarningPanel()
        closeOverlayWindows()
        removeKeyMonitor()
        countdownTimer?.invalidate()
        countdownTimer = nil
        isOverlayActive = false

        viewModel.timerService.reset(force: true)
        viewModel.syncActiveMonitors()
        viewModel.publishWidgetSnapshot()

        snoozeTimer?.invalidate()
        snoozeTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self, weak viewModel] _ in
            Task { @MainActor [weak self, weak viewModel] in
                guard let self, let viewModel else { return }
                guard !viewModel.autoStartGuardService.isScreenLocked else { return }
                guard viewModel.timerState == .idle, viewModel.currentSessionType != .pomodoro else { return }
                if viewModel.isBreakOverlayEnabled && !(self.suppressInCalls && self.callSuppression.isCallOrScreenShareActive()) {
                    self.presentFullScreenOverlay(viewModel: viewModel, autoStarted: true)
                } else {
                    viewModel.startFocus(suppressBreakOverlay: true, autoStarted: true)
                }
            }
        }
        return true
    }

    func showBreakComplete(viewModel: TimerViewModel, autoStartNext: Bool = false) {
        guard isOverlayActive else { return }
        countdownTimer?.invalidate()
        countdownTimer = nil

        let countdownDuration = autoStartNext ? warningSeconds : 10
        if autoStartNext && countdownDuration <= 0 {
            dismiss()
            if !viewModel.autoStartGuardService.isScreenLocked {
                viewModel.startFocus(autoStarted: true)
            }
            return
        }

        completionRemainingSeconds = max(1, countdownDuration)
        state.autoStartNextOnComplete = autoStartNext
        state.phase = .completed(completionRemainingSeconds)

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self, weak viewModel] _ in
            Task { @MainActor [weak self, weak viewModel] in
                guard let self else { return }
                self.completionRemainingSeconds -= 1
                if self.completionRemainingSeconds <= 0 {
                    self.countdownTimer?.invalidate()
                    self.countdownTimer = nil
                    self.dismiss()
                    if autoStartNext, let viewModel, !viewModel.autoStartGuardService.isScreenLocked {
                        viewModel.startFocus(autoStarted: true)
                    }
                } else {
                    self.state.phase = .completed(self.completionRemainingSeconds)
                }
            }
        }
    }

    func dismiss() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        removeKeyMonitor()
        closeWarningPanel()
        closeOverlayWindows()
        isOverlayActive = false
        isTransitionCountdownActive = false
        state.isPreview = false
        state.autoStartNextOnComplete = false
    }

    func cancelTransitionPill() {
        snoozeTimer?.invalidate()
        snoozeTimer = nil
        if isTransitionCountdownActive {
            countdownTimer?.invalidate()
            countdownTimer = nil
            closeWarningPanel()
        }
    }

    func cancelPending() {
        snoozeTimer?.invalidate()
        snoozeTimer = nil
        dismiss()
    }

    // MARK: - Private Helpers

    private func showTransitionCountdownPill(
        for targetType: SessionType,
        seconds: Int,
        viewModel: TimerViewModel,
        presentOverlayOnComplete: Bool
    ) {
        transitionRemainingSeconds = seconds
        let isFocusTarget = targetType == .pomodoro

        isTransitionCountdownActive = true
        state.isPreview = false
        state.autoStartNextOnComplete = false
        state.phase = isFocusTarget ? .focusCountdown(transitionRemainingSeconds) : .warning(transitionRemainingSeconds)
        state.canSnooze = !isFocusTarget && snoozesUsedThisSession < 1

        let view = TransitionCountdownPillView(
            timerViewModel: viewModel,
            overlayState: state,
            onStartNow: { [weak self, weak viewModel] in
                guard let self, let viewModel else { return }
                self.countdownTimer?.invalidate()
                self.countdownTimer = nil
                self.closeWarningPanel()
                if presentOverlayOnComplete && targetType != .pomodoro {
                    self.presentFullScreenOverlay(viewModel: viewModel, autoStarted: false)
                } else {
                    viewModel.startFocus(suppressBreakOverlay: targetType != .pomodoro, autoStarted: false)
                }
            },
            onSnooze: isFocusTarget ? nil : { [weak self, weak viewModel] in
                guard let self, let viewModel else { return }
                self.snoozeBreak(viewModel: viewModel)
            },
            onStop: { [weak viewModel] in
                viewModel?.stopCycle()
            }
        )

        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        let panelWidth: CGFloat = 396
        let panelHeight: CGFloat = 54
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = NSPoint(
            x: screenFrame.midX - panelWidth / 2,
            y: screenFrame.maxY - panelHeight - 18
        )

        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: panelWidth, height: panelHeight)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentViewController = hosting
        panel.orderFrontRegardless()
        warningPanel = panel

        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self, weak viewModel] _ in
            Task { @MainActor [weak self, weak viewModel] in
                guard let self, let viewModel else { return }
                self.transitionRemainingSeconds -= 1
                if self.transitionRemainingSeconds <= 0 {
                    self.countdownTimer?.invalidate()
                    self.countdownTimer = nil
                    self.closeWarningPanel()
                    guard !viewModel.autoStartGuardService.isScreenLocked else { return }
                    if presentOverlayOnComplete && targetType != .pomodoro {
                        self.presentFullScreenOverlay(viewModel: viewModel, autoStarted: true)
                    } else {
                        viewModel.startFocus(suppressBreakOverlay: targetType != .pomodoro, autoStarted: true)
                    }
                } else {
                    self.state.phase = isFocusTarget
                        ? .focusCountdown(self.transitionRemainingSeconds)
                        : .warning(self.transitionRemainingSeconds)
                }
            }
        }
    }

    private func closeWarningPanel() {
        warningPanel?.close()
        warningPanel = nil
        isTransitionCountdownActive = false
    }

    private func closeOverlayWindows() {
        for window in overlayWindows {
            window.close()
        }
        overlayWindows.removeAll()
    }

    private func installKeyMonitor(viewModel: TimerViewModel) {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak viewModel] event in
            guard let self, let viewModel else { return event }
            let isEscape = event.keyCode == 53
            guard isEscape else { return event }

            if self.state.isPreview {
                self.dismiss()
                return nil
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let emergencyChord: NSEvent.ModifierFlags = [.command, .option, .shift]
            if flags.contains(emergencyChord) {
                self.dismiss()
                viewModel.skip()
                return nil
            }

            if self.state.strictness == .soft {
                self.dismiss()
                return nil
            }

            if case .completed = self.state.phase {
                if self.state.autoStartNextOnComplete && !self.state.isPreview {
                    viewModel.stopCycle()
                } else {
                    self.dismiss()
                }
                return nil
            }

            return nil
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

// MARK: - Transition Countdown HUD Pill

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

// MARK: - Primary Break Overlay

struct BreakOverlayView: View {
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
                    .animation(.linear(duration: 0.4), value: displayedProgress)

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
        withAnimation(.easeOut(duration: 0.2)) {
            holdProgress = 0
        }
    }

    private func completedContent(autoDismissSeconds: Int) -> some View {
        VStack(spacing: 20) {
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

            Text(overlayState.autoStartNextOnComplete ? "Starting Focus in \(autoDismissSeconds)s" : "Closing in \(autoDismissSeconds)s")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}

// MARK: - 4-4-4-4 Box Breathing Cue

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

// MARK: - Secondary Display Overlay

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
