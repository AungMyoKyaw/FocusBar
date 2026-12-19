import XCTest
import SwiftUI
import SwiftData
import AppKit
@testable import FocusBar

@MainActor
final class AppStoreScreenshotCaptureTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private let desktopScale: CGFloat = 3.0 // 1280 x 800 pt -> 3840 x 2400 px (True 4K 16:10)
    private let rawScale: CGFloat = 4.0 // Ultra-crisp 4x HiDPI raw assets
    private let desktop4KSize = CGSize(width: 1280, height: 800)

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "AppStoreScreenshotCaptureTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        try await super.tearDown()
    }

    private func makeInMemoryContainer() -> ModelContainer {
        FocusBarModelContainerFactory.makeContainer(defaults: defaults, inMemoryOnly: true)
    }

    private func makeTimerViewModel(container: ModelContainer) -> TimerViewModel {
        let timerService = TimerService(defaults: defaults, debounceInterval: 0)
        let gamificationVM = GamificationViewModel(defaults: defaults)
        let vm = TimerViewModel(
            timerService: timerService,
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: gamificationVM,
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = container.mainContext
        return vm
    }

    private func seedRealisticData(container: ModelContainer) throws {
        defaults.set(1_420, forKey: UserDefaultsKeys.currentXP)
        defaults.set(5, forKey: UserDefaultsKeys.currentLevel)
        defaults.set(12, forKey: UserDefaultsKeys.currentStreak)
        let streakDayFmt = DateFormatter()
        streakDayFmt.locale = Locale(identifier: "en_US_POSIX")
        streakDayFmt.calendar = Calendar(identifier: .gregorian)
        streakDayFmt.dateFormat = "yyyy-MM-dd"
        defaults.set(streakDayFmt.string(from: Date()), forKey: UserDefaultsKeys.lastStreakDate)
        defaults.set(1, forKey: UserDefaultsKeys.streakFreezesRemaining)
        defaults.set(4, forKey: UserDefaultsKeys.dailyGoal)
        defaults.set("Ship FocusBar 3.1", forKey: UserDefaultsKeys.quickTaskTitle)
        defaults.set("Coding", forKey: UserDefaultsKeys.quickTaskTag)

        let projects = [
            Project(name: "FocusBar v3", colorHex: "#E8412C", weeklyGoalMinutes: 480),
            Project(name: "System Design", colorHex: "#3B82F6", weeklyGoalMinutes: 360),
            Project(name: "Technical Writing", colorHex: "#10B981", weeklyGoalMinutes: 240)
        ]
        for project in projects {
            container.mainContext.insert(project)
        }
        defaults.set(projects[0].id.uuidString, forKey: UserDefaultsKeys.selectedProjectId)

        let calendar = Calendar.current
        let now = Date()
        let tasks = [
            ("Ship FocusBar 3.1", "Coding"),
            ("Refine Chronograph Dial", "Design"),
            ("Write Release Notes", "Writing"),
            ("SwiftData Query Audit", "Coding"),
            ("App Store Metadata", "Planning"),
            ("Study Combine Timers", "Study")
        ]
        let hoursPool = [9, 10, 10, 11, 13, 14, 14, 15, 16, 17, 19, 20]
        let recentCounts = [5, 4, 6, 3, 5, 4, 2, 5, 4, 6, 3, 4, 5, 4]
        let weekdayPattern = [4, 5, 3, 6, 4, 2, 5, 3]

        for dayOffset in 0..<182 {
            guard let dayDate = calendar.date(byAdding: .day, value: -dayOffset, to: now) else { continue }
            let startOfDay = calendar.startOfDay(for: dayDate)
            let weekday = calendar.component(.weekday, from: startOfDay)
            let isWeekend = (weekday == 1 || weekday == 7)
            let count: Int
            if dayOffset < recentCounts.count {
                count = recentCounts[dayOffset]
            } else if isWeekend {
                count = (dayOffset % 3 == 0) ? 0 : ((dayOffset % 2) + 1)
            } else {
                count = weekdayPattern[dayOffset % weekdayPattern.count]
            }
            guard count > 0 else { continue }

            var totalMinutes = 0
            var totalXP = 0
            for idx in 0..<count {
                let hour = hoursPool[(dayOffset * 3 + idx) % hoursPool.count]
                let startTime = calendar.date(bySettingHour: hour, minute: 15, second: 0, of: startOfDay) ?? startOfDay
                let task = tasks[(dayOffset + idx) % tasks.count]
                let project = projects[(dayOffset + idx) % projects.count]
                let session = Session(
                    startTime: startTime,
                    duration: 1500,
                    type: .pomodoro,
                    completed: true,
                    xpEarned: 35,
                    taskTitle: task.0,
                    tag: task.1,
                    projectId: project.id,
                    projectName: project.name
                )
                container.mainContext.insert(session)
                totalMinutes += 25
                totalXP += 35
            }
            container.mainContext.insert(
                DailyStats(
                    date: startOfDay,
                    pomodorosCompleted: count,
                    totalFocusMinutes: totalMinutes,
                    streakMaintained: count >= 4,
                    xpEarned: totalXP
                )
            )
        }

        let unlockedIds = [
            "first_focus", "dip_your_toes", "getting_serious", "level_five",
            "week_warrior", "half_day", "early_bird", "task_master", "century_club"
        ]
        for (idx, id) in unlockedIds.enumerated() {
            let unlockedDate = calendar.date(byAdding: .day, value: -idx, to: now) ?? now
            container.mainContext.insert(Achievement(type: id, unlockedAt: unlockedDate))
        }
        try container.mainContext.save()
    }

    private func saveScreenshot(_ data: Data, named attachmentName: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func render4KWindow<V: View>(
        _ content: V,
        title: String,
        windowSize: CGSize,
        desktopHeight: CGFloat = 800,
        statusSymbol: String = "timer",
        statusTitle: String = "",
        isDark: Bool = false
    ) throws -> Data {
        let sceneSize = CGSize(width: desktop4KSize.width, height: max(800, desktopHeight))
        let appearance: NSAppearance.Name = isDark ? .darkAqua : .aqua
        let bgNSColor = isDark
            ? NSColor(calibratedRed: 0.085, green: 0.095, blue: 0.115, alpha: 1.0)
            : NSColor(calibratedRed: 0.905, green: 0.915, blue: 0.935, alpha: 1.0)

        let scene = MacBook4KDesktopScene(
            statusSymbol: statusSymbol,
            statusTitle: statusTitle,
            highlightStatusItem: false,
            isDark: isDark,
            showMenuBar: true,
            desktopSize: sceneSize
        ) {
            MacOSWindowChrome(title: title, isDark: isDark) {
                content.frame(width: windowSize.width, height: windowSize.height)
            }
            .padding(.vertical, 20)
        }
        return try renderHiDPIOffscreen(
            scene,
            size: sceneSize,
            scale: desktopScale,
            appearance: appearance,
            opaqueBackground: bgNSColor
        )
    }

    private func render4KPopover<V: View>(
        _ content: V,
        popoverSize: CGSize,
        statusSymbol: String = "timer",
        statusTitle: String = "",
        isDark: Bool = false
    ) throws -> Data {
        let appearance: NSAppearance.Name = isDark ? .darkAqua : .aqua
        let bgNSColor = isDark
            ? NSColor(calibratedRed: 0.085, green: 0.095, blue: 0.115, alpha: 1.0)
            : NSColor(calibratedRed: 0.905, green: 0.915, blue: 0.935, alpha: 1.0)

        let scene = MacBook4KDesktopScene(
            statusSymbol: statusSymbol,
            statusTitle: statusTitle,
            highlightStatusItem: true,
            isDark: isDark,
            showMenuBar: true,
            desktopSize: desktop4KSize
        ) {
            HStack {
                Spacer()
                VStack {
                    MacOSPopoverChrome(isDark: isDark) {
                        content.frame(width: popoverSize.width, height: popoverSize.height)
                    }
                    .padding(.top, 4)
                    .padding(.trailing, 32)
                    Spacer()
                }
            }
        }
        return try renderHiDPIOffscreen(
            scene,
            size: desktop4KSize,
            scale: desktopScale,
            appearance: appearance,
            opaqueBackground: bgNSColor
        )
    }

    func testCaptureAllAppStoreRawScenarios() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["FOCUSBAR_CAPTURE_RAW"] == "1" else {
            throw XCTSkip("Set FOCUSBAR_CAPTURE_RAW=1 to capture raw App Store screenshots.")
        }

        let container = makeInMemoryContainer()
        try seedRealisticData(container: container)
        let vm = makeTimerViewModel(container: container)
        vm.onLaunch(registerHotkeys: false)

        try captureMainWindowScreenshots(vm: vm, container: container)
        try captureMenuBarScreenshots(vm: vm, container: container)
        try captureFloatingAndOverlayScreenshots(vm: vm, container: container)
        try captureStatsAndAchievementsScreenshots(container: container)
        try captureSettingsAndOnboardingScreenshots(vm: vm, container: container)
    }

    private func captureMainWindowScreenshots(vm: TimerViewModel, container: ModelContainer) throws {
        let size = CGSize(width: 1120, height: 690)
        vm.stopCycle()

        saveScreenshot(
            try render4KWindow(
                MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .statistics).modelContainer(container),
                title: "FocusBar",
                windowSize: size,
                statusTitle: ""
            ),
            named: "screenshots__main-window-statistics.png"
        )
        saveScreenshot(
            try render4KWindow(
                MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .statistics).modelContainer(container),
                title: "FocusBar",
                windowSize: size,
                statusTitle: "",
                isDark: true
            ),
            named: "screenshots__main-window-statistics-dark.png"
        )
        saveScreenshot(
            try render4KWindow(
                MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .achievements).modelContainer(container),
                title: "FocusBar",
                windowSize: size,
                statusTitle: ""
            ),
            named: "screenshots__main-window-achievements.png"
        )
        saveScreenshot(
            try render4KWindow(
                MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .settings).modelContainer(container),
                title: "FocusBar",
                windowSize: size,
                statusTitle: ""
            ),
            named: "screenshots__main-window-settings.png"
        )

        vm.startFocus(duration: 25)
        vm.timerService.remainingSeconds = 1122
        saveScreenshot(
            try render4KWindow(
                MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .statistics).modelContainer(container),
                title: "FocusBar",
                windowSize: size,
                statusSymbol: "timer",
                statusTitle: "18:42"
            ),
            named: "screenshots__main-window-active-focus.png"
        )
        vm.stopCycle()
    }

    private func captureMenuBarScreenshots(vm: TimerViewModel, container: ModelContainer) throws {
        let size = CGSize(width: 352, height: 560)
        vm.stopCycle()

        let rawReady = try renderHiDPIOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            scale: rawScale,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(rawReady, named: "raw__01-menubar-ready.png")
        saveScreenshot(rawReady, named: "screenshots__menubar-timer.png")
        saveScreenshot(
            try render4KPopover(MenuBarView(timerViewModel: vm).modelContainer(container), popoverSize: size),
            named: "screenshots__menubar-timer-4k.png"
        )

        vm.startFocus(duration: 25)
        vm.timerService.remainingSeconds = 1122
        let rawActive = try renderHiDPIOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            scale: rawScale,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(rawActive, named: "raw__02-active-pomodoro.png")
        saveScreenshot(rawActive, named: "screenshots__menubar-active.png")
        saveScreenshot(
            try render4KPopover(
                MenuBarView(timerViewModel: vm).modelContainer(container),
                popoverSize: size,
                statusTitle: "18:42"
            ),
            named: "screenshots__menubar-active-4k.png"
        )

        vm.pause()
        saveScreenshot(
            try render4KPopover(
                MenuBarView(timerViewModel: vm).modelContainer(container),
                popoverSize: size,
                statusSymbol: "pause.circle",
                statusTitle: "18:42"
            ),
            named: "screenshots__menubar-paused.png"
        )

        vm.timerService.isOvertime = true
        vm.timerService.overtimeSeconds = 135
        saveScreenshot(
            try render4KPopover(
                MenuBarView(timerViewModel: vm).modelContainer(container),
                popoverSize: size,
                statusTitle: "+02:15"
            ),
            named: "screenshots__menubar-overtime.png"
        )
        vm.stopCycle()

        vm.selectSessionType(.shortBreak)
        vm.startFocus(duration: 5)
        vm.timerService.remainingSeconds = 220
        saveScreenshot(
            try render4KPopover(
                MenuBarView(timerViewModel: vm).modelContainer(container),
                popoverSize: size,
                statusSymbol: "cup.and.saucer.fill",
                statusTitle: "03:40"
            ),
            named: "screenshots__menubar-short-break.png"
        )
        vm.stopCycle()

        vm.selectSessionType(.longBreak)
        vm.startFocus(duration: 15)
        vm.timerService.remainingSeconds = 735
        saveScreenshot(
            try render4KPopover(
                MenuBarView(timerViewModel: vm).modelContainer(container),
                popoverSize: size,
                statusSymbol: "leaf.fill",
                statusTitle: "12:15"
            ),
            named: "screenshots__menubar-long-break.png"
        )
        vm.stopCycle()

        vm.upcomingMeeting = UpcomingMeeting(title: "Design Sync", startDate: Date().addingTimeInterval(22 * 60))
        vm.pendingIdleTrimSeconds = 360
        vm.completedReminderPrompt = ReminderItem(id: "r1", title: "Ship FocusBar 3.1", listName: "Work", isCompleted: false)
        saveScreenshot(
            try render4KPopover(
                MenuBarView(timerViewModel: vm).modelContainer(container),
                popoverSize: CGSize(width: 352, height: 680)
            ),
            named: "screenshots__menubar-banners.png"
        )
        vm.upcomingMeeting = nil
        vm.dismissIdlePrompt()
        vm.dismissReminderPrompt()
    }

    private func captureFloatingAndOverlayScreenshots(vm: TimerViewModel, container: ModelContainer) throws {
        vm.startFocus(duration: 25)
        vm.timerService.remainingSeconds = 1122

        saveScreenshot(
            try render4KWidgetDesktop(floatingView(vm: vm, size: .micro).modelContainer(container), statusTitle: "18:42"),
            named: "screenshots__floating-micro.png"
        )

        let rawCompact = try renderHiDPIOffscreen(
            floatingView(vm: vm, size: .compact).modelContainer(container),
            size: FloatingWidgetSize.compact.dimensions,
            scale: rawScale,
            opaqueBackground: nil
        )
        saveScreenshot(rawCompact, named: "raw__04b-floating-timer-compact.png")
        saveScreenshot(
            try render4KWidgetDesktop(floatingView(vm: vm, size: .compact).modelContainer(container), statusTitle: "18:42"),
            named: "screenshots__floating-compact.png"
        )

        let rawExpanded = try renderHiDPIOffscreen(
            floatingView(vm: vm, size: .expanded).modelContainer(container),
            size: FloatingWidgetSize.expanded.dimensions,
            scale: rawScale,
            opaqueBackground: nil
        )
        saveScreenshot(rawExpanded, named: "raw__04-floating-timer.png")
        saveScreenshot(
            try render4KWidgetDesktop(floatingView(vm: vm, size: .expanded).modelContainer(container), statusTitle: "18:42"),
            named: "screenshots__floating-expanded.png"
        )
        vm.stopCycle()

        let pillState = BreakOverlayState()
        pillState.phase = .warning(8)
        pillState.canSnooze = true
        saveScreenshot(
            try render4KWidgetDesktop(
                TransitionCountdownPillView(timerViewModel: vm, overlayState: pillState, onStartNow: {}, onSnooze: {}, onStop: {}),
                statusTitle: "00:00",
                pinTop: true
            ),
            named: "screenshots__transition-pill-break.png"
        )

        pillState.phase = .focusCountdown(5)
        saveScreenshot(
            try render4KWidgetDesktop(
                TransitionCountdownPillView(timerViewModel: vm, overlayState: pillState, onStartNow: {}, onSnooze: nil, onStop: {}),
                statusSymbol: "cup.and.saucer.fill",
                statusTitle: "00:00",
                pinTop: true
            ),
            named: "screenshots__transition-pill-focus.png"
        )

        try captureBreakOverlayVariants(vm: vm, container: container)
    }

    private func render4KWidgetDesktop<V: View>(
        _ widget: V,
        statusSymbol: String = "timer",
        statusTitle: String = "",
        pinTop: Bool = false
    ) throws -> Data {
        let scene = MacBook4KDesktopScene(
            statusSymbol: statusSymbol,
            statusTitle: statusTitle,
            isDark: false,
            showMenuBar: true,
            desktopSize: desktop4KSize
        ) {
            if pinTop {
                VStack {
                    widget.padding(.top, 24)
                    Spacer()
                }
            } else {
                widget.scaleEffect(1.5)
            }
        }
        return try renderHiDPIOffscreen(
            scene,
            size: desktop4KSize,
            scale: desktopScale,
            appearance: .aqua,
            opaqueBackground: NSColor(calibratedRed: 0.905, green: 0.915, blue: 0.935, alpha: 1.0)
        )
    }

    private func captureBreakOverlayVariants(vm: TimerViewModel, container: ModelContainer) throws {
        let darkBg = NSColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
        vm.selectSessionType(.shortBreak)
        vm.startFocus(duration: 5)
        vm.timerService.remainingSeconds = 264

        let overlayState = BreakOverlayState()
        overlayState.phase = .active
        overlayState.isPreview = false
        overlayState.canSnooze = true
        overlayState.physicalCue = "Look 20ft away · Stand up · Breathe"
        overlayState.earnedXP = 35

        overlayState.strictness = .friction
        saveScreenshot(
            try renderHiDPIOffscreen(
                breakOverlay(vm: vm, state: overlayState).modelContainer(container),
                size: CGSize(width: 680, height: 680),
                scale: rawScale,
                appearance: .darkAqua,
                opaqueBackground: darkBg
            ),
            named: "raw__03-break-overlay.png"
        )
        saveScreenshot(
            try renderHiDPIOffscreen(
                breakOverlay(vm: vm, state: overlayState).modelContainer(container),
                size: desktop4KSize,
                scale: desktopScale,
                appearance: .darkAqua,
                opaqueBackground: darkBg
            ),
            named: "screenshots__break-overlay-friction.png"
        )

        overlayState.strictness = .soft
        saveScreenshot(
            try renderHiDPIOffscreen(
                breakOverlay(vm: vm, state: overlayState).modelContainer(container),
                size: desktop4KSize,
                scale: desktopScale,
                appearance: .darkAqua,
                opaqueBackground: darkBg
            ),
            named: "screenshots__break-overlay-soft.png"
        )

        overlayState.strictness = .hardcore
        saveScreenshot(
            try renderHiDPIOffscreen(
                breakOverlay(vm: vm, state: overlayState).modelContainer(container),
                size: desktop4KSize,
                scale: desktopScale,
                appearance: .darkAqua,
                opaqueBackground: darkBg
            ),
            named: "screenshots__break-overlay-hardcore.png"
        )

        overlayState.phase = .completed(6)
        overlayState.autoStartNextOnComplete = true
        saveScreenshot(
            try renderHiDPIOffscreen(
                breakOverlay(vm: vm, state: overlayState).modelContainer(container),
                size: desktop4KSize,
                scale: desktopScale,
                appearance: .darkAqua,
                opaqueBackground: darkBg
            ),
            named: "screenshots__break-overlay-completed.png"
        )

        overlayState.phase = .active
        saveScreenshot(
            try renderHiDPIOffscreen(
                SecondaryBreakOverlayView(timerViewModel: vm, overlayState: overlayState).modelContainer(container),
                size: desktop4KSize,
                scale: desktopScale,
                appearance: .darkAqua,
                opaqueBackground: darkBg
            ),
            named: "screenshots__break-overlay-secondary-display.png"
        )
        vm.stopCycle()
    }

    private func captureStatsAndAchievementsScreenshots(container: ModelContainer) throws {
        saveScreenshot(
            try renderHiDPIOffscreen(
                StatsView(defaults: defaults, initialTimeRange: .weekly).modelContainer(container),
                size: CGSize(width: 820, height: 860),
                scale: rawScale,
                opaqueBackground: .windowBackgroundColor
            ),
            named: "raw__05-stats-charts.png"
        )

        let ranges: [(StatsViewModel.TimeRange, String)] = [
            (.daily, "stats-today.png"),
            (.weekly, "stats-week.png"),
            (.monthly, "stats-month.png"),
            (.yearly, "stats-year.png"),
            (.allTime, "stats-all-time.png")
        ]
        for (range, fileName) in ranges {
            saveScreenshot(
                try render4KWindow(
                    StatsView(defaults: defaults, initialTimeRange: range).modelContainer(container),
                    title: "Statistics",
                    windowSize: CGSize(width: 880, height: 920),
                    desktopHeight: 1020
                ),
                named: "screenshots__\(fileName)"
            )
        }

        let filters: [(AchievementsView.Filter, String)] = [
            (.all, "achievements-all.png"),
            (.unlocked, "achievements-unlocked.png"),
            (.locked, "achievements-locked.png")
        ]
        for (filter, fileName) in filters {
            if filter == .all {
                saveScreenshot(
                    try renderHiDPIOffscreen(
                        AchievementsView(initialFilter: filter).modelContainer(container),
                        size: CGSize(width: 720, height: 640),
                        scale: rawScale,
                        opaqueBackground: .windowBackgroundColor
                    ),
                    named: "raw__06-achievements.png"
                )
            }
            saveScreenshot(
                try render4KWindow(
                    AchievementsView(initialFilter: filter).modelContainer(container),
                    title: "Achievements",
                    windowSize: CGSize(width: 840, height: 680)
                ),
                named: "screenshots__\(fileName)"
            )
        }
    }

    private func captureSettingsAndOnboardingScreenshots(vm: TimerViewModel, container: ModelContainer) throws {
        defaults.set(AmbientSoundMode.customMix.rawValue, forKey: UserDefaultsKeys.ambientSoundMode)
        defaults.set(true, forKey: UserDefaultsKeys.distractionGuardEnabled)
        defaults.set("com.apple.Safari, com.tinyspeck.slackmacgap", forKey: UserDefaultsKeys.blockedBundleIDs)

        struct TabCapture {
            let tab: SettingsView.SettingsTab
            let height: CGFloat
            let fileName: String
        }
        let tabConfigs: [TabCapture] = [
            TabCapture(tab: .timer, height: 740, fileName: "settings-timer.png"),
            TabCapture(tab: .audio, height: 980, fileName: "settings-audio.png"),
            TabCapture(tab: .integrations, height: 760, fileName: "settings-integrations.png"),
            TabCapture(tab: .display, height: 640, fileName: "settings-display.png"),
            TabCapture(tab: .goals, height: 640, fileName: "settings-goals.png"),
            TabCapture(tab: .data, height: 600, fileName: "settings-data.png"),
            TabCapture(tab: .about, height: 600, fileName: "settings-about.png")
        ]
        for config in tabConfigs {
            if config.tab == .timer {
                saveScreenshot(
                    try renderHiDPIOffscreen(
                        SettingsView(timerViewModel: vm, defaults: defaults, initialTab: .timer).modelContainer(container),
                        size: CGSize(width: 640, height: 740),
                        scale: rawScale,
                        opaqueBackground: .windowBackgroundColor
                    ),
                    named: "raw__07-settings.png"
                )
            }
            let desktopHeight = max(800, config.height + 110)
            let data = try render4KWindow(
                SettingsView(timerViewModel: vm, defaults: defaults, initialTab: config.tab).modelContainer(container),
                title: "Settings",
                windowSize: CGSize(width: 680, height: config.height),
                desktopHeight: desktopHeight
            )
            if config.tab == .timer {
                saveScreenshot(data, named: "screenshots__settings.png")
            }
            saveScreenshot(data, named: "screenshots__\(config.fileName)")
        }

        saveScreenshot(
            try render4KWindow(
                DistractionAppPickerSheet(blockedBundleIDs: .constant("com.apple.Safari")),
                title: "Choose Distracting Apps",
                windowSize: CGSize(width: 440, height: 460)
            ),
            named: "screenshots__settings-distraction-app-picker.png"
        )

        saveScreenshot(
            try renderHiDPIOffscreen(
                OnboardingContainerView(defaults: defaults, initialStep: .welcome).modelContainer(container),
                size: CGSize(width: 480, height: 560),
                scale: rawScale,
                opaqueBackground: .windowBackgroundColor
            ),
            named: "raw__08-onboarding.png"
        )
        saveScreenshot(
            try render4KWindow(
                OnboardingContainerView(defaults: defaults, initialStep: .welcome).modelContainer(container),
                title: "Welcome to FocusBar",
                windowSize: CGSize(width: 480, height: 560)
            ),
            named: "screenshots__onboarding-welcome.png"
        )
        saveScreenshot(
            try render4KWindow(
                OnboardingContainerView(
                    defaults: defaults,
                    initialStep: .permissions,
                    notificationStatus: .granted,
                    reminderStatus: .unknown
                ).modelContainer(container),
                title: "Welcome to FocusBar",
                windowSize: CGSize(width: 480, height: 560)
            ),
            named: "screenshots__onboarding-permissions.png"
        )
        saveScreenshot(
            try render4KWindow(
                OnboardingContainerView(
                    defaults: defaults,
                    initialStep: .ready,
                    notificationStatus: .granted,
                    reminderStatus: .granted
                ).modelContainer(container),
                title: "Welcome to FocusBar",
                windowSize: CGSize(width: 480, height: 560)
            ),
            named: "screenshots__onboarding-ready.png"
        )
    }

    private func floatingView(vm: TimerViewModel, size: FloatingWidgetSize) -> some View {
        FloatingTimerView(
            timerViewModel: vm,
            widgetSize: size,
            isLocked: false,
            onSelectSize: { _ in },
            onCycleSize: {},
            onToggleLock: {},
            onClose: {}
        )
    }

    private func breakOverlay(vm: TimerViewModel, state: BreakOverlayState) -> some View {
        BreakOverlayView(
            timerViewModel: vm,
            overlayState: state,
            onSnooze: {},
            onSkipBreak: {},
            onStartNextFocus: {},
            onStopCycle: {},
            onDismiss: {}
        )
    }
}
