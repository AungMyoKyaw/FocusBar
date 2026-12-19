import XCTest
import SwiftUI
import SwiftData
import AppKit
@testable import FocusBar

@MainActor
final class AppStoreScreenshotCaptureTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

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

            let daily = DailyStats(
                date: startOfDay,
                pomodorosCompleted: count,
                totalFocusMinutes: totalMinutes,
                streakMaintained: count >= 4,
                xpEarned: totalXP
            )
            container.mainContext.insert(daily)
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

    private func renderRetinaOffscreen<V: View>(
        _ view: V,
        size: CGSize,
        appearance: NSAppearance.Name = .aqua,
        opaqueBackground: NSColor? = .windowBackgroundColor
    ) throws -> Data {
        let resolvedAppearance = NSAppearance(named: appearance)
        let colorScheme: ColorScheme = appearance == .darkAqua ? .dark : .light
        let styledView = view.environment(\.colorScheme, colorScheme)
        let hostingView = NSHostingView(rootView: styledView)
        hostingView.appearance = resolvedAppearance
        hostingView.frame = NSRect(origin: .zero, size: size)

        // Attach to an unordered offscreen window so AppKit/SwiftUI never steals focus or shows UI.
        let offscreenWindow = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        offscreenWindow.isReleasedWhenClosed = false
        offscreenWindow.appearance = resolvedAppearance
        offscreenWindow.backgroundColor = opaqueBackground ?? .clear
        offscreenWindow.isOpaque = (opaqueBackground != nil)
        offscreenWindow.contentView = hostingView
        defer { offscreenWindow.close() }

        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()

        let scale = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width) * scale,
            pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "AppStoreScreenshotCaptureTests", code: 1)
        }
        rep.size = size

        if let opaqueBackground, let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            resolvedAppearance?.performAsCurrentDrawingAppearance {
                opaqueBackground.setFill()
                NSRect(origin: .zero, size: size).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
        }

        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "AppStoreScreenshotCaptureTests", code: 2)
        }
        return pngData
    }

    private func saveScreenshot(_ data: Data, named attachmentName: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func darkWindowColor() -> NSColor {
        NSColor(calibratedWhite: 0.12, alpha: 1.0)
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
        let size = CGSize(width: 1040, height: 680)
        vm.stopCycle()

        let statsLight = try renderRetinaOffscreen(
            MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .statistics)
                .modelContainer(container),
            size: size,
            appearance: .aqua,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(statsLight, named: "screenshots__main-window-statistics.png")

        let statsDark = try renderRetinaOffscreen(
            MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .statistics)
                .modelContainer(container),
            size: size,
            appearance: .darkAqua,
            opaqueBackground: darkWindowColor()
        )
        saveScreenshot(statsDark, named: "screenshots__main-window-statistics-dark.png")

        let achievementsPng = try renderRetinaOffscreen(
            MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .achievements)
                .modelContainer(container),
            size: size,
            appearance: .aqua,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(achievementsPng, named: "screenshots__main-window-achievements.png")

        let settingsPng = try renderRetinaOffscreen(
            MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .settings)
                .modelContainer(container),
            size: size,
            appearance: .aqua,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(settingsPng, named: "screenshots__main-window-settings.png")

        vm.startFocus(duration: 25)
        vm.timerService.remainingSeconds = 1122
        let activeFocusPng = try renderRetinaOffscreen(
            MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .statistics)
                .modelContainer(container),
            size: size,
            appearance: .aqua,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(activeFocusPng, named: "screenshots__main-window-active-focus.png")
        vm.stopCycle()
    }

    private func captureMenuBarScreenshots(vm: TimerViewModel, container: ModelContainer) throws {
        let size = CGSize(width: 352, height: 560)
        vm.stopCycle()

        let readyPng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(readyPng, named: "raw__01-menubar-ready.png")
        saveScreenshot(readyPng, named: "screenshots__menubar-timer.png")

        vm.startFocus(duration: 25)
        vm.timerService.remainingSeconds = 1122
        let activePng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(activePng, named: "raw__02-active-pomodoro.png")
        saveScreenshot(activePng, named: "screenshots__menubar-active.png")

        vm.pause()
        let pausedPng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(pausedPng, named: "screenshots__menubar-paused.png")

        vm.timerService.isOvertime = true
        vm.timerService.overtimeSeconds = 135
        let overtimePng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(overtimePng, named: "screenshots__menubar-overtime.png")
        vm.stopCycle()

        vm.selectSessionType(.shortBreak)
        vm.startFocus(duration: 5)
        vm.timerService.remainingSeconds = 220
        let shortBreakPng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(shortBreakPng, named: "screenshots__menubar-short-break.png")
        vm.stopCycle()

        vm.selectSessionType(.longBreak)
        vm.startFocus(duration: 15)
        vm.timerService.remainingSeconds = 735
        let longBreakPng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: size,
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(longBreakPng, named: "screenshots__menubar-long-break.png")
        vm.stopCycle()

        vm.upcomingMeeting = UpcomingMeeting(title: "Design Sync", startDate: Date().addingTimeInterval(22 * 60))
        vm.pendingIdleTrimSeconds = 360
        vm.completedReminderPrompt = ReminderItem(id: "r1", title: "Ship FocusBar 3.1", listName: "Work", isCompleted: false)
        let bannersPng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm).modelContainer(container),
            size: CGSize(width: 352, height: 680),
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(bannersPng, named: "screenshots__menubar-banners.png")
        vm.upcomingMeeting = nil
        vm.dismissIdlePrompt()
        vm.dismissReminderPrompt()
    }

    private func captureFloatingAndOverlayScreenshots(vm: TimerViewModel, container: ModelContainer) throws {
        vm.startFocus(duration: 25)
        vm.timerService.remainingSeconds = 1122

        let microPng = try renderRetinaOffscreen(
            floatingView(vm: vm, size: .micro).modelContainer(container),
            size: FloatingWidgetSize.micro.dimensions,
            opaqueBackground: nil
        )
        saveScreenshot(microPng, named: "screenshots__floating-micro.png")

        let compactPng = try renderRetinaOffscreen(
            floatingView(vm: vm, size: .compact).modelContainer(container),
            size: FloatingWidgetSize.compact.dimensions,
            opaqueBackground: nil
        )
        saveScreenshot(compactPng, named: "raw__04b-floating-timer-compact.png")
        saveScreenshot(compactPng, named: "screenshots__floating-compact.png")

        let expandedPng = try renderRetinaOffscreen(
            floatingView(vm: vm, size: .expanded).modelContainer(container),
            size: FloatingWidgetSize.expanded.dimensions,
            opaqueBackground: nil
        )
        saveScreenshot(expandedPng, named: "raw__04-floating-timer.png")
        saveScreenshot(expandedPng, named: "screenshots__floating-expanded.png")
        vm.stopCycle()

        let pillState = BreakOverlayState()
        pillState.phase = .warning(8)
        pillState.canSnooze = true
        let breakPillPng = try renderRetinaOffscreen(
            TransitionCountdownPillView(timerViewModel: vm, overlayState: pillState, onStartNow: {}, onSnooze: {}, onStop: {}),
            size: CGSize(width: 396, height: 54),
            opaqueBackground: nil
        )
        saveScreenshot(breakPillPng, named: "screenshots__transition-pill-break.png")

        pillState.phase = .focusCountdown(5)
        let focusPillPng = try renderRetinaOffscreen(
            TransitionCountdownPillView(timerViewModel: vm, overlayState: pillState, onStartNow: {}, onSnooze: nil, onStop: {}),
            size: CGSize(width: 396, height: 54),
            opaqueBackground: nil
        )
        saveScreenshot(focusPillPng, named: "screenshots__transition-pill-focus.png")

        try captureBreakOverlayVariants(vm: vm, container: container)
    }

    private func captureBreakOverlayVariants(vm: TimerViewModel, container: ModelContainer) throws {
        let darkBg = NSColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
        let size = CGSize(width: 820, height: 680)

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
        let frictionPng = try renderRetinaOffscreen(
            breakOverlay(vm: vm, state: overlayState).modelContainer(container),
            size: size,
            appearance: .darkAqua,
            opaqueBackground: darkBg
        )
        saveScreenshot(frictionPng, named: "raw__03-break-overlay.png")
        saveScreenshot(frictionPng, named: "screenshots__break-overlay-friction.png")

        overlayState.strictness = .soft
        let softPng = try renderRetinaOffscreen(
            breakOverlay(vm: vm, state: overlayState).modelContainer(container),
            size: size,
            appearance: .darkAqua,
            opaqueBackground: darkBg
        )
        saveScreenshot(softPng, named: "screenshots__break-overlay-soft.png")

        overlayState.strictness = .hardcore
        let hardcorePng = try renderRetinaOffscreen(
            breakOverlay(vm: vm, state: overlayState).modelContainer(container),
            size: size,
            appearance: .darkAqua,
            opaqueBackground: darkBg
        )
        saveScreenshot(hardcorePng, named: "screenshots__break-overlay-hardcore.png")

        overlayState.phase = .completed(6)
        overlayState.autoStartNextOnComplete = true
        let completedPng = try renderRetinaOffscreen(
            breakOverlay(vm: vm, state: overlayState).modelContainer(container),
            size: size,
            appearance: .darkAqua,
            opaqueBackground: darkBg
        )
        saveScreenshot(completedPng, named: "screenshots__break-overlay-completed.png")

        overlayState.phase = .active
        let secondaryPng = try renderRetinaOffscreen(
            SecondaryBreakOverlayView(timerViewModel: vm, overlayState: overlayState).modelContainer(container),
            size: CGSize(width: 820, height: 520),
            appearance: .darkAqua,
            opaqueBackground: darkBg
        )
        saveScreenshot(secondaryPng, named: "screenshots__break-overlay-secondary-display.png")
        vm.stopCycle()
    }

    private func captureStatsAndAchievementsScreenshots(container: ModelContainer) throws {
        let rawStats = try renderRetinaOffscreen(
            StatsView(defaults: defaults, initialTimeRange: .weekly).modelContainer(container),
            size: CGSize(width: 780, height: 860),
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(rawStats, named: "raw__05-stats-charts.png")

        let ranges: [(StatsViewModel.TimeRange, String)] = [
            (.daily, "stats-today.png"),
            (.weekly, "stats-week.png"),
            (.monthly, "stats-month.png"),
            (.yearly, "stats-year.png"),
            (.allTime, "stats-all-time.png")
        ]
        for (range, fileName) in ranges {
            let png = try renderRetinaOffscreen(
                StatsView(defaults: defaults, initialTimeRange: range).modelContainer(container),
                size: CGSize(width: 780, height: 920),
                opaqueBackground: .windowBackgroundColor
            )
            saveScreenshot(png, named: "screenshots__\(fileName)")
        }

        let filters: [(AchievementsView.Filter, String)] = [
            (.all, "achievements-all.png"),
            (.unlocked, "achievements-unlocked.png"),
            (.locked, "achievements-locked.png")
        ]
        for (filter, fileName) in filters {
            let png = try renderRetinaOffscreen(
                AchievementsView(initialFilter: filter).modelContainer(container),
                size: CGSize(width: 720, height: 640),
                opaqueBackground: .windowBackgroundColor
            )
            if filter == .all {
                saveScreenshot(png, named: "raw__06-achievements.png")
            }
            saveScreenshot(png, named: "screenshots__\(fileName)")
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
            let png = try renderRetinaOffscreen(
                SettingsView(timerViewModel: vm, defaults: defaults, initialTab: config.tab).modelContainer(container),
                size: CGSize(width: 640, height: config.height),
                opaqueBackground: .windowBackgroundColor
            )
            if config.tab == .timer {
                saveScreenshot(png, named: "raw__07-settings.png")
                saveScreenshot(png, named: "screenshots__settings.png")
            }
            saveScreenshot(png, named: "screenshots__\(config.fileName)")
        }

        let pickerPng = try renderRetinaOffscreen(
            DistractionAppPickerSheet(blockedBundleIDs: .constant("com.apple.Safari")),
            size: CGSize(width: 440, height: 460),
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(pickerPng, named: "screenshots__settings-distraction-app-picker.png")

        let welcomePng = try renderRetinaOffscreen(
            OnboardingContainerView(defaults: defaults, initialStep: .welcome).modelContainer(container),
            size: CGSize(width: 480, height: 560),
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(welcomePng, named: "raw__08-onboarding.png")
        saveScreenshot(welcomePng, named: "screenshots__onboarding-welcome.png")

        let permissionsPng = try renderRetinaOffscreen(
            OnboardingContainerView(
                defaults: defaults,
                initialStep: .permissions,
                notificationStatus: .granted,
                reminderStatus: .unknown
            ).modelContainer(container),
            size: CGSize(width: 480, height: 560),
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(permissionsPng, named: "screenshots__onboarding-permissions.png")

        let readyPng = try renderRetinaOffscreen(
            OnboardingContainerView(
                defaults: defaults,
                initialStep: .ready,
                notificationStatus: .granted,
                reminderStatus: .granted
            ).modelContainer(container),
            size: CGSize(width: 480, height: 560),
            opaqueBackground: .windowBackgroundColor
        )
        saveScreenshot(readyPng, named: "screenshots__onboarding-ready.png")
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
