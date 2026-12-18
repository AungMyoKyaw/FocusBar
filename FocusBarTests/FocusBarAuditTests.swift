import XCTest
import SwiftData
@testable import FocusBar

@MainActor
final class FocusBarAuditTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "FocusBarAuditTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        try await super.tearDown()
    }

    private func makeInMemoryContainer() throws -> ModelContainer {
        FocusBarModelContainerFactory.makeContainer(defaults: defaults, inMemoryOnly: true)
    }

    func testOvertimeSecondsPersistedToSwiftDataSession() throws {
        defaults.set(true, forKey: UserDefaultsKeys.overtimeEnabled)
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let timerService = TimerService(defaults: defaults, debounceInterval: 0, clock: { now })
        let vm = TimerViewModel(
            timerService: timerService,
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = context

        vm.startFocus(duration: 1)
        now = now.addingTimeInterval(60 + 95)
        timerService.tick()
        XCTAssertTrue(vm.isOvertime)
        XCTAssertEqual(vm.overtimeSeconds, 95)

        vm.completeOvertimeSession()

        let sessions = try context.fetch(FetchDescriptor<Session>())
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions.first?.overtimeSeconds, 95)
        XCTAssertEqual(sessions.first?.duration, 155)
    }

    func testNegativeExtendActiveSessionWhileRunningDoesNotPrematurelyExpire() {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let service = TimerService(defaults: defaults, debounceInterval: 0, clock: { now })

        service.start(duration: 5) // 300s
        now = now.addingTimeInterval(240) // 240s elapsed, 60s remaining
        service.tick()
        XCTAssertEqual(service.remainingSeconds, 60)

        // Shrinking by -5m while 240s already elapsed should clamp to at least 60s remaining
        service.extendActiveSession(by: -5)
        XCTAssertEqual(service.state, .running)
        XCTAssertGreaterThanOrEqual(service.remainingSeconds, 60)

        now = now.addingTimeInterval(1)
        service.tick()
        XCTAssertEqual(service.state, .running)
    }

    func testStreakFreezeUpdatesLastStreakDateToPreventDoubleConsumption() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"

        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()

        let service = StreakService(defaults: defaults)
        defaults.set(Calendar.current.component(.weekOfYear, from: Date()), forKey: UserDefaultsKeys.lastFreezeResetWeek)
        service.currentStreak = 6
        service.streakFreezesRemaining = 1
        service.lastStreakDate = formatter.string(from: twoDaysAgo)

        service.checkAndUpdateStreak()
        XCTAssertEqual(service.currentStreak, 6)
        XCTAssertEqual(service.streakFreezesRemaining, 0)
        XCTAssertEqual(service.lastStreakDate, formatter.string(from: yesterday))

        // Second check on the same day must NOT reset the streak
        service.checkAndUpdateStreak()
        XCTAssertEqual(service.currentStreak, 6)
    }

    func testExportImportPreservesProjectMetadataAndResetAllDataClearsEverything() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let project = Project(name: "FocusBar Release", colorHex: "#E8412C", weeklyGoalMinutes: 300)
        context.insert(project)

        let session = Session(
            startTime: Date(),
            duration: 1500,
            type: .pomodoro,
            completed: true,
            xpEarned: 25,
            taskTitle: "Fix bugs",
            overtimeSeconds: 30,
            projectId: project.id,
            projectName: project.name
        )
        context.insert(session)
        try context.save()

        let exportService = ExportService(defaults: defaults)
        let data = try exportService.encodeExportData(sessions: [session], achievements: [], dailyStats: [])
        let decoded = try exportService.decodeExportData(data)

        let restoreContainer = try makeInMemoryContainer()
        let restoreContext = restoreContainer.mainContext
        let summary = try exportService.applyImport(decoded, modelContext: restoreContext)
        XCTAssertEqual(summary.sessionsImported, 1)

        let restoredSessions = try restoreContext.fetch(FetchDescriptor<Session>())
        XCTAssertEqual(restoredSessions.first?.projectId, project.id)
        XCTAssertEqual(restoredSessions.first?.projectName, "FocusBar Release")
        XCTAssertEqual(restoredSessions.first?.overtimeSeconds, 30)

        defaults.set(project.id.uuidString, forKey: UserDefaultsKeys.selectedProjectId)
        defaults.set("Some task", forKey: UserDefaultsKeys.quickTaskTitle)
        try exportService.resetAllData(modelContext: context)

        XCTAssertTrue(try context.fetch(FetchDescriptor<Session>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<Project>()).isEmpty)
        XCTAssertNil(defaults.string(forKey: UserDefaultsKeys.selectedProjectId))
        XCTAssertNil(defaults.string(forKey: UserDefaultsKeys.quickTaskTitle))
    }

    func testStatsViewModelBestDayUpdatesWithManualSessionsAndDeletion() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let statsVM = StatsViewModel(defaults: defaults)
        statsVM.timeRange = .weekly

        let now = Date()
        statsVM.addManualSession(durationMinutes: 25, taskTitle: "Task 1", tag: "Coding", notes: "", date: now, modelContext: context)
        statsVM.addManualSession(durationMinutes: 25, taskTitle: "Task 2", tag: "Coding", notes: "", date: now, modelContext: context)

        XCTAssertEqual(statsVM.totalSessions, 2)
        XCTAssertEqual(statsVM.bestDayPomodoros, 2)

        if let first = statsVM.sessions.first {
            statsVM.deleteSession(first, modelContext: context)
        }
        XCTAssertEqual(statsVM.totalSessions, 1)
        XCTAssertEqual(statsVM.bestDayPomodoros, 1)
    }

    func testTimerViewModelLoadsAndClearsSelectedProjectOnLaunch() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let project = Project(name: "Deep Work")
        context.insert(project)
        try context.save()

        defaults.set(project.id.uuidString, forKey: UserDefaultsKeys.selectedProjectId)

        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = context
        vm.onLaunch(registerHotkeys: false)
        XCTAssertEqual(vm.selectedProjectName, "Deep Work")

        context.delete(project)
        try context.save()

        vm.onLaunch(registerHotkeys: false)
        XCTAssertNil(vm.selectedProjectId)
        XCTAssertNil(vm.selectedProjectName)
    }

    func testSoundServiceStopAmbientWhenAlreadyOffIsSafe() {
        let sound = SoundService()
        XCTAssertFalse(sound.isAmbientRunning)
        sound.stopAmbient()
        XCTAssertFalse(sound.isAmbientRunning)
    }

    func testBreakOverlayStateReflectsBreathingGuidePreference() {
        defaults.set(false, forKey: UserDefaultsKeys.breakBreathingGuideEnabled)
        let controller = BreakOverlayController(defaults: defaults)
        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )

        controller.presentPreviewOverlay(viewModel: vm)
        XCTAssertFalse(controller.state.isBreathingGuideEnabled)
        controller.dismiss()
    }

    func testAppIntentsDriveTimerViewModelViaCommandBridge() async throws {
        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        let previous = FocusBarCommandBridge.shared.timerViewModel
        FocusBarCommandBridge.shared.timerViewModel = vm
        defer { FocusBarCommandBridge.shared.timerViewModel = previous }

        let startIntent = StartFocusIntent()
        startIntent.durationMinutes = 15
        startIntent.task = "Audit Intents"
        _ = try await startIntent.perform()
        XCTAssertEqual(vm.timerState, .running)
        XCTAssertEqual(vm.quickTaskTitle, "Audit Intents")

        _ = try await PauseResumeFocusIntent().perform()
        XCTAssertEqual(vm.timerState, .paused)

        _ = try await ResetTimerIntent().perform()
        XCTAssertEqual(vm.timerState, .idle)
    }

    func testStatsViewModelEmptySingleAndMultiPointAcrossTimeRanges() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let statsVM = StatsViewModel(defaults: defaults)

        // Empty dataset across all time ranges
        for range in StatsViewModel.TimeRange.allCases {
            statsVM.timeRange = range
            statsVM.loadStats(modelContext: context)
            XCTAssertEqual(statsVM.totalSessions, 0)
            XCTAssertEqual(statsVM.focusByHour.count, 24)
            // swiftlint:disable:next empty_count
            XCTAssertTrue(statsVM.focusByHour.allSatisfy { $0.count == 0 })
            XCTAssertTrue(statsVM.taskBreakdown.isEmpty)
            XCTAssertTrue(statsVM.projectBreakdown.isEmpty)
        }

        // Single-point and multi-point sessions across time ranges
        let now = Date()
        statsVM.timeRange = .daily
        statsVM.addManualSession(durationMinutes: 25, taskTitle: "Chart Edge Case", tag: "Design", notes: "", date: now, modelContext: context)
        XCTAssertEqual(statsVM.totalSessions, 1)
        XCTAssertEqual(statsVM.taskBreakdown.count, 1)
        XCTAssertEqual(statsVM.focusByHour.reduce(0) { $0 + $1.count }, 1)

        statsVM.addManualSession(durationMinutes: 50, taskTitle: "Second Task", tag: "Coding", notes: "", date: now.addingTimeInterval(-3600), modelContext: context)
        for range in StatsViewModel.TimeRange.allCases {
            statsVM.timeRange = range
            statsVM.loadStats(modelContext: context)
            XCTAssertEqual(statsVM.focusByHour.count, 24)
            XCTAssertGreaterThanOrEqual(statsVM.totalSessions, 1)
        }
    }

    func testProgressClampingBoundsForOverlayAndTimer() {
        let state = BreakOverlayState()
        state.previewTotalSeconds = 0
        state.previewRemainingSeconds = 100
        XCTAssertEqual(state.previewProgress, 0)

        state.previewTotalSeconds = 300
        state.previewRemainingSeconds = 400
        XCTAssertEqual(state.previewProgress, 0)

        state.previewRemainingSeconds = -10
        XCTAssertEqual(state.previewProgress, 1)

        let timerVM = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        XCTAssertEqual(timerVM.sessionProgress, 0)
    }

    func testZeroStreakDoesNotConsumeFreezeOrResetOnStaleLastStreakDate() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"

        let threeDaysAgo = Calendar.current.date(byAdding: .day, value: -3, to: Date()) ?? Date()
        let service = StreakService(defaults: defaults)
        defaults.set(Calendar.current.component(.weekOfYear, from: Date()), forKey: UserDefaultsKeys.lastFreezeResetWeek)
        service.currentStreak = 0
        service.streakFreezesRemaining = 1
        service.lastStreakDate = formatter.string(from: threeDaysAgo)

        service.checkAndUpdateStreak()

        XCTAssertEqual(service.currentStreak, 0)
        XCTAssertEqual(service.streakFreezesRemaining, 1)
        XCTAssertFalse(service.hasUsedStreakFreeze)
    }

    func testExhaustedFreezeClearsLastStreakDateWhenResettingStreak() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"

        let threeDaysAgo = Calendar.current.date(byAdding: .day, value: -3, to: Date()) ?? Date()
        let service = StreakService(defaults: defaults)
        defaults.set(Calendar.current.component(.weekOfYear, from: Date()), forKey: UserDefaultsKeys.lastFreezeResetWeek)
        service.currentStreak = 5
        service.streakFreezesRemaining = 0
        service.lastStreakDate = formatter.string(from: threeDaysAgo)

        service.checkAndUpdateStreak()

        XCTAssertEqual(service.currentStreak, 0)
        XCTAssertEqual(service.lastStreakDate, "")
    }
}
