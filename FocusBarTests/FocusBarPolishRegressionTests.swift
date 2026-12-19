import XCTest
import SwiftData
import AppKit
@testable import FocusBar

@MainActor
final class FocusBarPolishRegressionTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "FocusBarPolishRegressionTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults?.removePersistentDomain(forName: suiteName)
        defaults = nil
        try await super.tearDown()
    }

    private func makeInMemoryContainer() -> ModelContainer {
        FocusBarModelContainerFactory.makeContainer(defaults: defaults, inMemoryOnly: true)
    }

    func testSameDayDoubleStreakIncrementIsPreventedAndSessionRecordsGoalBonusXP() throws {
        defaults.set(2, forKey: UserDefaultsKeys.dailyGoal)
        let container = makeInMemoryContainer()
        let context = container.mainContext

        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let timerService = TimerService(defaults: defaults, debounceInterval: 0, clock: { now })
        let gamificationVM = GamificationViewModel(defaults: defaults)
        let vm = TimerViewModel(
            timerService: timerService,
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: gamificationVM,
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = context

        // Complete 1st session
        vm.startFocus(duration: 1)
        now = now.addingTimeInterval(60)
        timerService.tick()

        // Complete 2nd session -> meets dailyGoal (2)
        vm.selectSessionType(.pomodoro)
        vm.startFocus(duration: 1)
        now = now.addingTimeInterval(60)
        timerService.tick()

        XCTAssertEqual(gamificationVM.currentStreak, 1)

        let sessions = try context.fetch(
            FetchDescriptor<Session>(sortBy: [SortDescriptor(\.startTime, order: .forward)])
        )
        let pomodoros = sessions.filter { $0.type == SessionType.pomodoro.rawValue }
        XCTAssertEqual(pomodoros.count, 2)
        XCTAssertEqual(
            pomodoros.last?.xpEarned,
            gamificationVM.lastEarnedXP,
            "Persisted Session.xpEarned must include dailyGoalBonusXP when goal is met."
        )

        // Calling processSessionComplete again on the same day with dailyPomodoros == dailyGoal
        // (e.g. after deleting a session or adjusting dailyGoal) must NOT double-increment streak.
        gamificationVM.processSessionComplete(
            sessionType: .pomodoro,
            durationSeconds: 1500,
            dailyPomodoros: 2,
            modelContext: context,
            notificationService: NotificationService(defaults: defaults)
        )
        XCTAssertEqual(gamificationVM.currentStreak, 1)
    }

    func testSnoozeBreakWithinDebounceWindowForcesTimerReset() {
        defaults.set(0, forKey: UserDefaultsKeys.breakOverlayWarningSeconds)
        defaults.set(false, forKey: UserDefaultsKeys.breakOverlaySuppressInCalls)

        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let timerService = TimerService(defaults: defaults, debounceInterval: 0.3, clock: { fixedNow })
        let controller = BreakOverlayController(defaults: defaults)
        let vm = TimerViewModel(
            timerService: timerService,
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            breakOverlayController: controller,
            defaults: defaults
        )

        vm.selectSessionType(.shortBreak)
        controller.presentFullScreenOverlay(viewModel: vm, autoStarted: true)
        XCTAssertEqual(vm.timerState, .running)

        // Immediately snooze within the 300ms debounce window
        XCTAssertTrue(controller.snoozeBreak(viewModel: vm))
        XCTAssertEqual(vm.timerState, .idle, "Snoozing a break must force-reset the active break timer even within 300ms.")
        controller.cancelPending()
    }

    func testSelectingProjectIdUpdatesSelectedProjectName() throws {
        let container = makeInMemoryContainer()
        let context = container.mainContext
        let project = Project(name: "Core Focus")
        context.insert(project)
        try context.save()

        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = context
        vm.selectedProjectId = project.id
        XCTAssertEqual(vm.selectedProjectName, "Core Focus")
    }

    func testDailyStatsStreakMaintainedSurvivesExportImport() throws {
        let container = makeInMemoryContainer()
        let context = container.mainContext
        let stats = DailyStats(
            date: Date(),
            pomodorosCompleted: 4,
            totalFocusMinutes: 100,
            streakMaintained: true,
            xpEarned: 150
        )
        context.insert(stats)
        try context.save()

        let exportService = ExportService(defaults: defaults)
        let data = try exportService.encodeExportData(sessions: [], achievements: [], dailyStats: [stats])
        let decoded = try exportService.decodeExportData(data)

        let restoreContainer = makeInMemoryContainer()
        let restoreContext = restoreContainer.mainContext
        _ = try exportService.applyImport(decoded, modelContext: restoreContext)

        let restoredStats = try restoreContext.fetch(FetchDescriptor<DailyStats>())
        XCTAssertEqual(restoredStats.first?.streakMaintained, true)
    }

    func testStartFocusIntentClampsExtremeDurationAndTaskLength() async throws {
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

        let intent = StartFocusIntent()
        intent.durationMinutes = 9_999
        intent.task = String(repeating: "A", count: 400)
        _ = try await intent.perform()

        XCTAssertLessThanOrEqual(vm.timerService.totalDurationSeconds, 180 * 60)
        XCTAssertLessThanOrEqual(vm.quickTaskTitle.count, 200)
        vm.stopCycle()
    }

    func testOnTickUpdatesWidgetSnapshotAtMinuteBoundary() {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let timerService = TimerService(defaults: defaults, debounceInterval: 0, clock: { now })
        let vm = TimerViewModel(
            timerService: timerService,
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )

        vm.startFocus(duration: 2)
        now = now.addingTimeInterval(60)
        timerService.tick()

        let snapshot = WidgetSnapshotService.loadLatest(from: defaults)
        XCTAssertEqual(snapshot?.formattedTime, "01:00")
        vm.stopCycle()
    }

    func testStreakWeeklyFreezeResetsAcrossYearBoundary() {
        var fakeNow = Date(timeIntervalSince1970: 1_766_361_600) // Dec 22 2025 (ISO Week 52 of 2025)
        let service = StreakService(defaults: defaults, now: { fakeNow })
        service.currentStreak = 4
        service.recordDailyGoalMet()
        service.checkAndUpdateStreak()
        XCTAssertEqual(service.streakFreezesRemaining, 1)

        // Consume freeze
        XCTAssertTrue(service.useStreakFreeze())
        XCTAssertEqual(service.streakFreezesRemaining, 0)

        // Jump to Dec 21 2026 (same ISO Week 52, next year 2026) with an active streak from yesterday
        fakeNow = Date(timeIntervalSince1970: 1_797_811_200)
        defaults.set("2026-12-20", forKey: UserDefaultsKeys.lastStreakDate)
        service.checkAndUpdateStreak()
        XCTAssertEqual(
            service.streakFreezesRemaining,
            Constants.weeklyStreakFreezes,
            "Weekly freezes must reset across year boundaries even when weekOfYear matches."
        )
    }

    func testExportImportRestoresProjectsAndReloadsTimerViewModelOnReset() throws {
        let container = makeInMemoryContainer()
        let context = container.mainContext

        let project = Project(name: "Polish Pass", colorHex: "#3B82F6", weeklyGoalMinutes: 480)
        context.insert(project)
        try context.save()

        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = context
        vm.quickTaskTitle = "Kill bugs"
        vm.quickTaskTag = "Coding"
        vm.selectedProjectId = project.id
        XCTAssertEqual(vm.selectedProjectName, "Polish Pass")

        let exportService = ExportService(defaults: defaults)
        let data = try exportService.encodeExportData(
            sessions: [],
            achievements: [],
            dailyStats: [],
            projects: [project]
        )
        let decoded = try exportService.decodeExportData(data)

        // Reset and confirm reloadFromPersistence clears stale VM state
        try exportService.resetAllData(modelContext: context)
        vm.reloadFromPersistence()
        XCTAssertEqual(vm.quickTaskTitle, "")
        XCTAssertEqual(vm.quickTaskTag, "")
        XCTAssertNil(vm.selectedProjectId)
        XCTAssertNil(vm.selectedProjectName)

        // Import into fresh container and verify Project restoration
        let restoreContainer = makeInMemoryContainer()
        let restoreContext = restoreContainer.mainContext
        _ = try exportService.applyImport(decoded, modelContext: restoreContext)
        let restoredProjects = try restoreContext.fetch(FetchDescriptor<Project>())
        XCTAssertEqual(restoredProjects.count, 1)
        XCTAssertEqual(restoredProjects.first?.id, project.id)
        XCTAssertEqual(restoredProjects.first?.name, "Polish Pass")
        XCTAssertEqual(restoredProjects.first?.weeklyGoalMinutes, 480)
    }

    func testURLSchemeRoutingAndBoundaryClamping() throws {
        let delegate = FocusBarAppDelegate()
        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )

        let longTask = String(repeating: "X", count: 350)
        let startHighURL = try XCTUnwrap(URL(string: "focusbar://start?minutes=9999&task=\(longTask)"))
        delegate.handleURL(startHighURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .running)
        XCTAssertEqual(vm.timerService.totalDurationSeconds, 180 * 60)
        XCTAssertEqual(vm.quickTaskTitle.count, 200)

        let pauseURL = try XCTUnwrap(URL(string: "focusbar://pause"))
        delegate.handleURL(pauseURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .paused)

        let toggleURL = try XCTUnwrap(URL(string: "focusbar://toggle"))
        delegate.handleURL(toggleURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .running)

        let skipURL = try XCTUnwrap(URL(string: "focusbar://skip"))
        delegate.handleURL(skipURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .idle)
        XCTAssertEqual(vm.currentSessionType, .shortBreak)

        let startLowURL = try XCTUnwrap(URL(string: "focusbar://start?minutes=-5"))
        delegate.handleURL(startLowURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .running)
        XCTAssertEqual(vm.currentSessionType, .pomodoro)
        XCTAssertEqual(vm.timerService.totalDurationSeconds, 60)

        let unknownURL = try XCTUnwrap(URL(string: "focusbar://nonexistent"))
        delegate.handleURL(unknownURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .running)

        let resetURL = try XCTUnwrap(URL(string: "focusbar://reset"))
        delegate.handleURL(resetURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .idle)

        let tripleSlashURL = try XCTUnwrap(URL(string: "focusbar:///start?minutes=12&task=TripleSlash"))
        delegate.handleURL(tripleSlashURL, timerViewModel: vm)
        XCTAssertEqual(vm.timerState, .running)
        XCTAssertEqual(vm.quickTaskTitle, "TripleSlash")
        vm.stopCycle()
    }

    func testExportSanitizesCSVFormulasAndMarkdownTables() {
        let session = Session(
            startTime: Date(),
            duration: 1500,
            type: .pomodoro,
            completed: true,
            taskTitle: "=CMD('calc')\r\nline2",
            tag: "+tag|pipe",
            notes: "@SUM(A1:A2)",
            projectName: "Proj|A\nLine"
        )
        let exportService = ExportService(defaults: defaults)
        let csv = exportService.encodeCSV(sessions: [session])
        XCTAssertTrue(csv.contains("\"'=CMD('calc')"))
        XCTAssertTrue(csv.contains("'+tag|pipe"))
        XCTAssertTrue(csv.contains("'@SUM(A1:A2)"))

        let md = exportService.encodeMarkdown(sessions: [session], dailyStats: [])
        XCTAssertFalse(md.contains("Proj|A"))
        XCTAssertTrue(md.contains("Proj/A Line"))
    }

    func testImportClampsOverflowPreferencesAndRejectsUnknownAchievements() throws {
        let payload = ExportData(
            exportDate: ISO8601DateFormatter().string(from: Date()),
            sessions: [
                SessionExport(
                    session: Session(
                        startTime: Date(),
                        duration: 999_999_999,
                        type: .pomodoro,
                        completed: true,
                        xpEarned: 999_999_999,
                        taskTitle: "Overflow"
                    )
                )
            ],
            achievements: [
                AchievementExport(achievement: Achievement(type: "nonexistent_badge")),
                AchievementExport(achievement: Achievement(type: "first_focus"))
            ],
            dailyStats: [],
            projects: nil,
            preferences: [
                UserDefaultsKeys.pomodoroDuration: "999999999999999",
                UserDefaultsKeys.currentLevel: "999",
                UserDefaultsKeys.dailyGoal: "-10"
            ]
        )

        let container = makeInMemoryContainer()
        let context = container.mainContext
        let summary = try ExportService(defaults: defaults).applyImport(payload, modelContext: context)

        XCTAssertEqual(summary.achievementsImported, 1)
        let sessions = try context.fetch(FetchDescriptor<Session>())
        XCTAssertEqual(sessions.first?.duration, 86_400)
        XCTAssertEqual(sessions.first?.xpEarned, 100_000)
        XCTAssertEqual(defaults.integer(forKey: UserDefaultsKeys.pomodoroDuration), 180)
        XCTAssertEqual(defaults.integer(forKey: UserDefaultsKeys.currentLevel), 30)
        XCTAssertEqual(defaults.integer(forKey: UserDefaultsKeys.dailyGoal), 1)
    }

    func testMainWindowLaunchPreferenceReopenAndOpenURLRouting() throws {
        XCTAssertTrue(FocusBarAppDelegate.shouldOpenMainWindowOnLaunch(defaults: defaults))
        XCTAssertFalse(
            FocusBarAppDelegate.shouldOpenMainWindowOnLaunch(defaults: defaults, arguments: ["--background"])
        )

        let settingsVM = SettingsViewModel(defaults: defaults)
        XCTAssertTrue(settingsVM.openMainWindowOnLaunch)
        settingsVM.openMainWindowOnLaunch = false
        XCTAssertFalse(FocusBarAppDelegate.shouldOpenMainWindowOnLaunch(defaults: defaults))

        let delegate = FocusBarAppDelegate()
        XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp))

        XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
        XCTAssertEqual(delegate.lastRequestedWindowID, "main")

        let freshDelegate = FocusBarAppDelegate()
        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        let openURL = try XCTUnwrap(URL(string: "focusbar://open"))
        freshDelegate.handleURL(openURL, timerViewModel: vm)
        XCTAssertEqual(freshDelegate.lastRequestedWindowID, "main")

        freshDelegate.routeUserWindowRequest(id: "settings")
        XCTAssertEqual(freshDelegate.mainNavigationState.selectedSection, .settings)
        XCTAssertEqual(freshDelegate.lastRequestedWindowID, "main")

        freshDelegate.routeUserWindowRequest(id: "achievements")
        XCTAssertEqual(freshDelegate.mainNavigationState.selectedSection, .achievements)
        XCTAssertEqual(freshDelegate.lastRequestedWindowID, "main")

        freshDelegate.routeUserWindowRequest(id: "stats")
        XCTAssertEqual(freshDelegate.mainNavigationState.selectedSection, .statistics)
        XCTAssertEqual(freshDelegate.lastRequestedWindowID, "main")
    }

    func testHeatmapWeeksAreMondayAlignedAndFlagFutureDays() throws {
        let container = makeInMemoryContainer()
        let context = container.mainContext
        let statsVM = StatsViewModel(defaults: defaults)
        var cal = Calendar.current
        cal.firstWeekday = 2
        let today = cal.startOfDay(for: Date())
        let threeWeeksAgo = try XCTUnwrap(cal.date(byAdding: .day, value: -21, to: today))

        statsVM.addManualSession(durationMinutes: 25, taskTitle: "Today Task", tag: "Coding", notes: "", date: today, modelContext: context)
        statsVM.addManualSession(durationMinutes: 25, taskTitle: "Old Task", tag: "Coding", notes: "", date: threeWeeksAgo, modelContext: context)
        statsVM.addManualSession(durationMinutes: 25, taskTitle: "Old Task 2", tag: "Coding", notes: "", date: threeWeeksAgo, modelContext: context)

        let weeks = statsVM.heatmapWeeks
        XCTAssertEqual(weeks.count, 26)
        XCTAssertTrue(weeks.allSatisfy { $0.days.count == 7 })

        // Every column starts on Monday (weekday == 2) and ends on Sunday (weekday == 1).
        for week in weeks {
            XCTAssertEqual(cal.component(.weekday, from: week.days[0].date), 2)
            XCTAssertEqual(cal.component(.weekday, from: week.days[6].date), 1)
        }

        let allDays = weeks.flatMap(\.days)
        let todayCell = try XCTUnwrap(allDays.first(where: { cal.isDate($0.date, inSameDayAs: today) }))
        XCTAssertFalse(todayCell.isFuture)
        XCTAssertEqual(todayCell.count, 1)

        let pastCell = try XCTUnwrap(allDays.first(where: { cal.isDate($0.date, inSameDayAs: threeWeeksAgo) }))
        XCTAssertFalse(pastCell.isFuture)
        XCTAssertEqual(pastCell.count, 2)

        for cell in allDays where cell.date > today {
            XCTAssertTrue(cell.isFuture)
            XCTAssertEqual(cell.count, 0)
        }
    }
}
