import SwiftUI
import AppKit

final class BreakOverlayHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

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
                guard let self, self.isOverlayActive, let viewModel = self.activeViewModel else { return }
                self.presentWindows(viewModel: viewModel)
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
        let key = UserDefaultsKeys.breakOverlayStrictness
        let raw = defaults.string(forKey: key) ?? BreakOverlayStrictness.friction.rawValue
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
        state.isBreathingGuideEnabled = defaults.object(forKey: UserDefaultsKeys.breakBreathingGuideEnabled) as? Bool
            ?? true
        state.isPreview = true
        state.previewTotalSeconds = total
        state.previewRemainingSeconds = total
        state.phase = .active
        state.strictness = currentStrictness
        state.canSnooze = true
        state.earnedXP = max(25, viewModel.gamificationViewModel.lastEarnedXP)
        state.physicalCue = Self.physicalCues.randomElement() ?? Self.physicalCues[0]

        presentWindows(viewModel: viewModel)

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self, weak viewModel] _ in
            Task { @MainActor [weak self, weak viewModel] in
                guard let self, let viewModel, self.isOverlayActive, self.state.isPreview else { return }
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
        state.isBreathingGuideEnabled = defaults.object(forKey: UserDefaultsKeys.breakBreathingGuideEnabled) as? Bool
            ?? true
        state.isPreview = false
        state.autoStartNextOnComplete = false
        state.phase = .active
        state.strictness = currentStrictness
        state.canSnooze = snoozesUsedThisSession < 1
        state.earnedXP = viewModel.gamificationViewModel.lastEarnedXP
        state.physicalCue = Self.physicalCues.randomElement() ?? Self.physicalCues[0]

        presentWindows(viewModel: viewModel)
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
                let suppressed = self.suppressInCalls && self.callSuppression.isCallOrScreenShareActive()
                if viewModel.isBreakOverlayEnabled && !suppressed {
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

    private func presentWindows(viewModel: TimerViewModel) {
        activeViewModel = viewModel
        closeOverlayWindows()

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let isPrimary = (screen == primaryScreen)
            let rootView = makeOverlayRootView(isPrimary: isPrimary, viewModel: viewModel)
            let window = makeOverlayWindow(for: screen, rootView: rootView)
            if isPrimary {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate()
            }
            window.orderFrontRegardless()
            overlayWindows.append(window)
        }

        installKeyMonitor(viewModel: viewModel)
    }

    private func makeOverlayRootView(isPrimary: Bool, viewModel: TimerViewModel) -> AnyView {
        guard isPrimary else {
            return AnyView(SecondaryBreakOverlayView(timerViewModel: viewModel, overlayState: state))
        }
        return AnyView(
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
    }

    private func makeOverlayWindow(for screen: NSScreen, rootView: AnyView) -> BreakOverlayWindow {
        let hostingView = BreakOverlayHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.frame = NSRect(origin: .zero, size: screen.frame.size)
        hostingView.autoresizingMask = [.width, .height]
        let window = BreakOverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.setFrame(screen.frame, display: true)
        return window
    }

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
        state.phase = isFocusTarget
            ? .focusCountdown(transitionRemainingSeconds)
            : .warning(transitionRemainingSeconds)
        state.canSnooze = !isFocusTarget && snoozesUsedThisSession < 1

        let panel = makeTransitionPanel(
            for: targetType,
            isFocusTarget: isFocusTarget,
            viewModel: viewModel,
            presentOverlayOnComplete: presentOverlayOnComplete
        )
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

    private func makeTransitionPanel(
        for targetType: SessionType,
        isFocusTarget: Bool,
        viewModel: TimerViewModel,
        presentOverlayOnComplete: Bool
    ) -> NSPanel {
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
        let fallbackFrame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? fallbackFrame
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
        return panel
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
            guard event.keyCode == 53 else { return event }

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
