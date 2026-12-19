import XCTest
import SwiftUI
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

    func testStatsViewAndMainWindowFitWithinMinAndDefaultWidthsWithoutHorizontalOverflow() {
        let container = makeInMemoryContainer()
        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = container.mainContext

        let statsController = NSHostingController(
            rootView: StatsView(defaults: defaults)
                .modelContainer(container)
        )
        let statsFitted = statsController.sizeThatFits(in: CGSize(width: 640, height: 600))
        XCTAssertLessThanOrEqual(
            statsFitted.width,
            640,
            "StatsView must fit within 640pt width without horizontal overflow clipping inside MainWindowView."
        )

        let settingsController = NSHostingController(
            rootView: MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .settings)
                .modelContainer(container)
        )
        let settingsFitted = settingsController.sizeThatFits(in: CGSize(width: 990, height: 600))
        XCTAssertLessThanOrEqual(
            settingsFitted.width,
            990,
            "MainWindowView with Settings selected must fit within its 990pt minWidth."
        )
        XCTAssertLessThanOrEqual(
            settingsFitted.height,
            600,
            "MainWindowView with Settings selected must fit within its 600pt minHeight."
        )
    }

    func testTrimElapsedSecondsInOvertimeExitsOvertimeWhenRemainingPositive() {
        defaults.set(true, forKey: UserDefaultsKeys.overtimeEnabled)
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let service = TimerService(defaults: defaults, debounceInterval: 0, clock: { now })

        service.start(duration: 1) // 60s
        now = now.addingTimeInterval(75) // 15s into overtime
        service.tick()
        XCTAssertTrue(service.isOvertime)
        XCTAssertEqual(service.overtimeSeconds, 15)

        // User was away 45s (30s before end + 15s overtime) -> trimming 45s should exit overtime with 30s remaining
        service.trimElapsedSeconds(45)
        XCTAssertFalse(service.isOvertime, "Trimming past overtime into remaining duration must exit overtime.")
        XCTAssertEqual(service.overtimeSeconds, 0)
        XCTAssertEqual(service.remainingSeconds, 30)

        now = now.addingTimeInterval(5)
        service.tick()
        XCTAssertFalse(service.isOvertime)
        XCTAssertEqual(service.remainingSeconds, 25)

        // Also verify trimming while PAUSED in overtime does not include paused wall time
        now = now.addingTimeInterval(40) // 15s into overtime
        service.tick()
        XCTAssertTrue(service.isOvertime)
        XCTAssertEqual(service.overtimeSeconds, 15)
        service.pause()
        now = now.addingTimeInterval(120) // paused for 2 minutes
        service.trimElapsedSeconds(45)
        XCTAssertFalse(service.isOvertime)
        XCTAssertEqual(service.overtimeSeconds, 0)
        XCTAssertEqual(service.remainingSeconds, 30)
    }

    func testStreakFreezeDoesNotPreserveStreakAfterMultiDayAbsence() {
        let fixedNow = Date(timeIntervalSince1970: 1_766_361_600) // 2025-12-22
        let service = StreakService(defaults: defaults, now: { fixedNow })
        service.currentStreak = 10
        service.streakFreezesRemaining = 1

        // Last streak was 5 days ago (4 missed days) -> 1 freeze must NOT preserve a multi-day absence
        service.lastStreakDate = "2025-12-17"
        defaults.set(202_552, forKey: UserDefaultsKeys.lastFreezeResetWeek)

        service.checkAndUpdateStreak()
        XCTAssertEqual(service.currentStreak, 0, "A single streak freeze must only bridge 1 missed day, not multi-day absences.")
        XCTAssertEqual(service.lastStreakDate, "")
        XCTAssertEqual(service.streakFreezesRemaining, 1, "Freeze must not be wasted when the streak is already broken by a multi-day gap.")
    }

    func testLevelMilestoneAchievementUnlocksImmediatelyOnLevelCrossing() throws {
        let container = makeInMemoryContainer()
        let context = container.mainContext
        // Level 5 starts at 1,500 XP; start at 1,480 XP so a single Pomodoro (+25 XP) crosses into Level 5.
        defaults.set(1_480, forKey: UserDefaultsKeys.currentXP)
        defaults.set(4, forKey: UserDefaultsKeys.currentLevel)

        let session = Session(startTime: Date(), duration: 1500, type: .pomodoro, completed: true, xpEarned: 25)
        context.insert(session)
        try context.save()

        let gamificationVM = GamificationViewModel(defaults: defaults)
        _ = gamificationVM.processSessionComplete(
            sessionType: .pomodoro,
            durationSeconds: 1500,
            dailyPomodoros: 1,
            modelContext: context,
            notificationService: NotificationService(defaults: defaults)
        )

        XCTAssertEqual(gamificationVM.currentLevel, 5)
        let unlocked = try context.fetch(FetchDescriptor<Achievement>())
        XCTAssertTrue(
            unlocked.contains(where: { $0.type == "level_five" }),
            "level_five achievement must unlock on the session that reaches level 5, not one session later."
        )
    }

    func testExportImportDeduplicatesIntraFileDuplicates() throws {
        let container = makeInMemoryContainer()
        let context = container.mainContext
        let exportService = ExportService(defaults: defaults)

        let sessionID = UUID().uuidString
        let projectID = UUID().uuidString
        let exportData = ExportData(
            exportDate: ISO8601DateFormatter().string(from: Date()),
            sessions: [
                SessionExport(session: {
                    let item = Session(startTime: Date(), duration: 1500, type: .pomodoro, completed: true)
                    item.id = UUID(uuidString: sessionID) ?? UUID()
                    return item
                }()),
                SessionExport(session: {
                    let item = Session(startTime: Date(), duration: 1500, type: .pomodoro, completed: true)
                    item.id = UUID(uuidString: sessionID) ?? UUID()
                    return item
                }())
            ],
            achievements: [
                AchievementExport(achievement: Achievement(type: "first_focus", unlockedAt: Date())),
                AchievementExport(achievement: Achievement(type: "first_focus", unlockedAt: Date()))
            ],
            dailyStats: [
                DailyStatsExport(stats: DailyStats(date: Date(), pomodorosCompleted: 3, totalFocusMinutes: 75, streakMaintained: false, xpEarned: 75)),
                DailyStatsExport(stats: DailyStats(date: Date(), pomodorosCompleted: 3, totalFocusMinutes: 75, streakMaintained: false, xpEarned: 75))
            ],
            projects: [
                ProjectExport(project: Project(id: UUID(uuidString: projectID) ?? UUID(), name: "Dup")),
                ProjectExport(project: Project(id: UUID(uuidString: projectID) ?? UUID(), name: "Dup"))
            ],
            preferences: [:]
        )

        let summary = try exportService.applyImport(exportData, modelContext: context)
        XCTAssertEqual(summary.sessionsImported, 1)
        XCTAssertEqual(summary.achievementsImported, 1)
        XCTAssertEqual(summary.dailyStatsImported, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Project>()).count, 1)
    }

    func testFocusBarStartURLWithMinutesResetsPausedSession() throws {
        let delegate = FocusBarAppDelegate()
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        // Use production 0.3s debounceInterval so rapid reset+start cannot mask debounce bugs.
        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults, debounceInterval: 0.3, clock: { now }),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )

        vm.startFocus(duration: 25)
        now = now.addingTimeInterval(1.0)
        vm.pause()
        XCTAssertEqual(vm.timerState, .paused)
        XCTAssertEqual(vm.timerService.totalDurationSeconds, 25 * 60)

        now = now.addingTimeInterval(1.0)
        let url = try XCTUnwrap(URL(string: "focusbar://start?minutes=10"))
        delegate.handleURL(url, timerViewModel: vm)

        XCTAssertEqual(vm.timerState, .running)
        XCTAssertEqual(vm.timerService.totalDurationSeconds, 10 * 60, "focusbar://start?minutes=10 must start a 10m session even when paused.")
        vm.stopCycle()
    }

    func testYearlyFocusScoreUsesFullYearTargetAndDefaultDailyGoal() throws {
        let container = makeInMemoryContainer()
        let context = container.mainContext
        // Unset dailyGoal in defaults should fall back to Constants.defaultDailyGoal (4), not 1.
        let statsVM = StatsViewModel(defaults: defaults)
        statsVM.timeRange = .yearly

        // Insert 20 sessions (only ~5 days worth at default goal of 4/day)
        let now = Date()
        for idx in 0..<20 {
            let start = Calendar.current.date(byAdding: .day, value: -idx, to: now) ?? now
            context.insert(Session(startTime: start, duration: 1500, type: .pomodoro, completed: true))
        }
        try context.save()
        statsVM.loadStats(modelContext: context)

        // Previously: dailyGoal defaulted to 1 and daysSpan capped at 30 -> target = 30 -> 20/30 * 70 + 30 = 76!
        // With defaultDailyGoal (4) and 365 days -> volumeRatio is tiny, score must reflect realistic yearly progress (< 40).
        XCTAssertLessThan(statsVM.focusScore, 40, "Yearly focusScore with 20 sessions should not be inflated by a 30-day cap or dailyGoal=1 fallback.")
    }
}
