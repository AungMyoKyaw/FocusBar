import XCTest
import SwiftData
@testable import FocusBar

private struct MockCallSuppression: CallSuppressionChecking {
    let active: Bool
    func isCallOrScreenShareActive() -> Bool { active }
}

@MainActor
final class BreakOverlayTests: XCTestCase {
    private var testDefaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "BreakOverlayTests.\(UUID().uuidString)"
        testDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        testDefaults.set(0, forKey: UserDefaultsKeys.breakOverlayWarningSeconds)
        testDefaults.set(true, forKey: UserDefaultsKeys.breakOverlaySuppressInCalls)
        testDefaults.set(BreakOverlayStrictness.friction.rawValue, forKey: UserDefaultsKeys.breakOverlayStrictness)
    }

    override func tearDown() async throws {
        testDefaults.removePersistentDomain(forName: suiteName)
        testDefaults = nil
        try await super.tearDown()
    }

    func testStrictnessDisplayNames() {
        XCTAssertEqual(BreakOverlayStrictness.soft.rawValue, "soft")
        XCTAssertEqual(BreakOverlayStrictness.soft.displayName, "Soft")
        XCTAssertEqual(BreakOverlayStrictness.friction.rawValue, "friction")
        XCTAssertEqual(BreakOverlayStrictness.friction.displayName, "Friction")
        XCTAssertEqual(BreakOverlayStrictness.hardcore.rawValue, "hardcore")
        XCTAssertEqual(BreakOverlayStrictness.hardcore.displayName, "Hardcore")
    }

    func testGamificationLastEarnedXPSetOnCompletion() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Session.self, DailyStats.self, Achievement.self, configurations: config)
        let context = ModelContext(container)
        let gamification = GamificationViewModel(defaults: testDefaults)
        let notificationService = NotificationService()

        XCTAssertEqual(gamification.lastEarnedXP, 0)
        gamification.processSessionComplete(
            sessionType: .pomodoro,
            durationSeconds: 1500,
            dailyPomodoros: 1,
            modelContext: context,
            notificationService: notificationService
        )
        XCTAssertGreaterThan(gamification.lastEarnedXP, 0)
        XCTAssertEqual(testDefaults.integer(forKey: UserDefaultsKeys.currentXP), gamification.currentXP)
    }

    func testCallSuppressionSkipsOverlayAndReturnsFalse() {
        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: true),
            defaults: testDefaults
        )
        let timerVM = TimerViewModel()
        let triggered = controller.triggerBreakAfterFocus(viewModel: timerVM)

        XCTAssertFalse(triggered)
        XCTAssertFalse(controller.isOverlayActive)
        controller.cancelPending()
    }

    func testPreviewOverlayDoesNotMutateRealTimerState() {
        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: false),
            defaults: testDefaults
        )
        let timerVM = TimerViewModel()
        XCTAssertEqual(timerVM.timerState, .idle)

        controller.presentPreviewOverlay(viewModel: timerVM)
        XCTAssertTrue(controller.isOverlayActive)
        XCTAssertTrue(controller.state.isPreview)
        XCTAssertEqual(timerVM.timerState, .idle)

        controller.dismiss()
        XCTAssertFalse(controller.isOverlayActive)
        XCTAssertFalse(controller.state.isPreview)
        XCTAssertEqual(timerVM.timerState, .idle)
    }

    func testSnoozeEnforcesMaxOnePerSession() {
        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: false),
            defaults: testDefaults
        )
        let timerVM = TimerViewModel()

        XCTAssertTrue(controller.snoozeBreak(viewModel: timerVM))
        XCTAssertEqual(controller.snoozesUsedThisSession, 1)
        XCTAssertFalse(controller.state.canSnooze)
        XCTAssertFalse(controller.snoozeBreak(viewModel: timerVM))
        XCTAssertEqual(controller.snoozesUsedThisSession, 1)

        controller.cancelPending()
    }

    func testSettingsViewModelPersistsAndAppliesPresets() {
        let vm = SettingsViewModel(defaults: testDefaults)
        vm.applyPreset(TimerPreset(name: "Deep 50/10", focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20))
        XCTAssertEqual(vm.pomodoroDuration, 50)
        XCTAssertEqual(vm.shortBreakDuration, 10)
        XCTAssertEqual(vm.longBreakDuration, 20)
        XCTAssertEqual(testDefaults.integer(forKey: UserDefaultsKeys.pomodoroDuration), 50)

        vm.breakOverlayEnabled = false
        XCTAssertFalse(testDefaults.bool(forKey: UserDefaultsKeys.breakOverlayEnabled))
    }

    func testDistractionGuardUpdatesBlockedIDsDynamically() {
        let guardService = DistractionGuardService()
        guardService.startMonitoring(blockedBundleIDs: ["com.example.one"])
        XCTAssertTrue(guardService.isMonitoring)
        XCTAssertEqual(guardService.blockedBundleIDs, ["com.example.one"])

        guardService.startMonitoring(blockedBundleIDs: ["com.example.two"])
        XCTAssertTrue(guardService.isMonitoring)
        XCTAssertEqual(guardService.blockedBundleIDs, ["com.example.two"])

        guardService.startMonitoring(blockedBundleIDs: [])
        XCTAssertFalse(guardService.isMonitoring)
    }

    func testShowBreakCompleteAutoStartNextSetsPhaseAndStopCycleDismissesOverlay() {
        testDefaults.set(10, forKey: UserDefaultsKeys.breakOverlayWarningSeconds)
        testDefaults.set(true, forKey: UserDefaultsKeys.breakOverlayEnabled)

        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: false),
            defaults: testDefaults
        )
        let timerService = TimerService(defaults: testDefaults, debounceInterval: 0)
        let timerVM = TimerViewModel(
            timerService: timerService,
            breakOverlayController: controller,
            defaults: testDefaults
        )
        timerService.completedPomodorosInCycle = 2
        timerVM.selectSessionType(.shortBreak)
        controller.presentFullScreenOverlay(viewModel: timerVM)

        XCTAssertTrue(controller.isOverlayActive)
        controller.showBreakComplete(viewModel: timerVM, autoStartNext: true)
        XCTAssertEqual(controller.state.phase, .completed(10))
        XCTAssertTrue(controller.state.autoStartNextOnComplete)

        timerVM.stopCycle()
        XCTAssertFalse(controller.isOverlayActive)
        XCTAssertFalse(controller.state.autoStartNextOnComplete)
        XCTAssertEqual(timerVM.timerState, .idle)
        XCTAssertEqual(timerVM.currentSessionType, .pomodoro)
        XCTAssertEqual(timerVM.completedPomodorosInCycle, 2)
    }
}
