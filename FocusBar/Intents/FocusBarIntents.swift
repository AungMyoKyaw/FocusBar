import Foundation
import AppIntents

@MainActor
final class FocusBarCommandBridge {
    static let shared = FocusBarCommandBridge()
    weak var timerViewModel: TimerViewModel?

    private init() {}

    func waitForTimerViewModel(timeoutSeconds: Double = 2.0) async -> TimerViewModel? {
        if let vm = timerViewModel { return vm }
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            if let vm = timerViewModel { return vm }
        }
        return timerViewModel
    }
}

struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus Session"
    static let description = IntentDescription("Starts a FocusBar Pomodoro focus session, optionally with a custom duration and task name.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Duration (Minutes)")
    var durationMinutes: Int?

    @Parameter(title: "Task")
    var task: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = await FocusBarCommandBridge.shared.waitForTimerViewModel() else {
            return .result(dialog: "FocusBar is not ready yet.")
        }
        if let task {
            let sanitized = String(task.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
            if !sanitized.isEmpty {
                vm.quickTaskTitle = sanitized
            }
        }
        let clampedDuration = durationMinutes.map { min(max($0, 1), 180) }
        if vm.timerState == .idle {
            vm.selectSessionType(.pomodoro)
            vm.startFocus(duration: clampedDuration)
        } else if vm.timerState == .paused {
            vm.startFocus()
        }
        return .result(dialog: "FocusBar timer started (\(vm.formattedTime)).")
    }
}

struct PauseResumeFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause or Resume Focus"
    static let description = IntentDescription("Toggles pause/resume on the active FocusBar session.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = await FocusBarCommandBridge.shared.waitForTimerViewModel() else {
            return .result(dialog: "FocusBar is not ready yet.")
        }
        if vm.timerState == .idle {
            vm.startFocus()
            return .result(dialog: "Started FocusBar session.")
        }
        vm.togglePauseResume()
        let stateLabel = vm.timerState == .paused ? "Paused" : "Resumed"
        return .result(dialog: "\(stateLabel) FocusBar at \(vm.formattedTime).")
    }
}

struct SkipSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Skip Current Session"
    static let description = IntentDescription("Skips the current FocusBar session and advances to the next phase.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = await FocusBarCommandBridge.shared.waitForTimerViewModel() else {
            return .result(dialog: "FocusBar is not ready yet.")
        }
        vm.skip()
        return .result(dialog: "Skipped to \(vm.currentSessionType.displayName).")
    }
}

struct ResetTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Reset FocusBar Timer"
    static let description = IntentDescription("Resets the current FocusBar timer back to idle.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = await FocusBarCommandBridge.shared.waitForTimerViewModel() else {
            return .result(dialog: "FocusBar is not ready yet.")
        }
        vm.reset()
        return .result(dialog: "FocusBar timer reset.")
    }
}

struct GetFocusStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get FocusBar Status"
    static let description = IntentDescription("Returns the current FocusBar session state and remaining time.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let vm = await FocusBarCommandBridge.shared.waitForTimerViewModel(timeoutSeconds: 0.5) else {
            return .result(value: "Unavailable", dialog: "FocusBar is not running.")
        }
        let status: String
        switch vm.timerState {
        case .idle:
            status = "Idle (\(vm.currentSessionType.displayName) ready: \(vm.configuredDurationFormatted))"
        case .running:
            status = "Running \(vm.currentSessionType.displayName): \(vm.formattedTime)"
        case .paused:
            status = "Paused \(vm.currentSessionType.displayName): \(vm.formattedTime)"
        }
        return .result(value: status, dialog: "\(status)")
    }
}

struct FocusBarFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Configure FocusBar"
    static let description = IntentDescription("Customize FocusBar's distraction guard and break overlay whenever this macOS Focus Mode is active.")

    @Parameter(title: "Enable Distraction Guard", default: true)
    var enableDistractionGuard: Bool

    @Parameter(title: "Enable Break Overlay", default: true)
    var enableBreakOverlay: Bool

    var displayRepresentation: DisplayRepresentation {
        let guardLabel = enableDistractionGuard ? "Guard On" : "Guard Off"
        let overlayLabel = enableBreakOverlay ? "Overlay On" : "Overlay Off"
        return DisplayRepresentation(title: "FocusBar", subtitle: "\(guardLabel) · \(overlayLabel)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(enableDistractionGuard, forKey: UserDefaultsKeys.distractionGuardEnabled)
        UserDefaults.standard.set(enableBreakOverlay, forKey: UserDefaultsKeys.breakOverlayEnabled)
        FocusBarCommandBridge.shared.timerViewModel?.syncActiveMonitors()
        return .result()
    }
}

struct FocusBarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartFocusIntent(),
            phrases: ["Start focus in \(.applicationName)", "Start Pomodoro in \(.applicationName)"],
            shortTitle: "Start Focus",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: PauseResumeFocusIntent(),
            phrases: ["Pause or resume \(.applicationName)"],
            shortTitle: "Pause / Resume",
            systemImageName: "pause.circle"
        )
        AppShortcut(
            intent: SkipSessionIntent(),
            phrases: ["Skip session in \(.applicationName)"],
            shortTitle: "Skip Session",
            systemImageName: "forward.end"
        )
        AppShortcut(
            intent: GetFocusStatusIntent(),
            phrases: ["Check \(.applicationName) status"],
            shortTitle: "Focus Status",
            systemImageName: "clock"
        )
    }
}
