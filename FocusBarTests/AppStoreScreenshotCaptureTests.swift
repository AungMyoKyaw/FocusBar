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
        defaults.set("Ship FocusBar 3.0.1", forKey: UserDefaultsKeys.quickTaskTitle)
        defaults.set("Coding", forKey: UserDefaultsKeys.quickTaskTag)

        let calendar = Calendar.current
        let now = Date()
        let tasks = [
            ("Ship FocusBar 3.0.1", "Coding"),
            ("Refine Chronograph Dial", "Design"),
            ("Write Release Notes", "Writing"),
            ("SwiftData Query Audit", "Coding"),
            ("App Store Metadata", "Planning"),
            ("Study Combine Timers", "Study")
        ]
        let hoursPool = [9, 10, 10, 11, 13, 14, 14, 15, 16, 17, 19, 20]

        // Populate full 16 weeks (112 days) for rich heatmap & hourly charts
        for dayOffset in 0..<112 {
            guard let dayDate = calendar.date(byAdding: .day, value: -dayOffset, to: now) else { continue }
            let startOfDay = calendar.startOfDay(for: dayDate)
            let weekday = calendar.component(.weekday, from: startOfDay) // 1=Sun..7=Sat
            let isWeekend = (weekday == 1 || weekday == 7)

            let count: Int
            if dayOffset < 14 {
                // Recent 2 weeks: active 12-day streak
                let recentCounts = [5, 4, 6, 3, 5, 4, 2, 5, 4, 6, 3, 4, 5, 4]
                count = recentCounts[dayOffset]
            } else if isWeekend {
                count = (dayOffset % 3 == 0) ? 0 : ((dayOffset % 2) + 1)
            } else {
                let pattern = [4, 5, 3, 6, 4, 2, 5, 3]
                count = pattern[dayOffset % pattern.count]
            }

            guard count > 0 else { continue }

            var totalMinutes = 0
            var totalXP = 0

            for idx in 0..<count {
                let hour = hoursPool[(dayOffset * 3 + idx) % hoursPool.count]
                let startTime = calendar.date(bySettingHour: hour, minute: 15, second: 0, of: startOfDay) ?? startOfDay
                let task = tasks[(dayOffset + idx) % tasks.count]
                let session = Session(
                    startTime: startTime,
                    duration: 1500,
                    type: .pomodoro,
                    completed: true,
                    xpEarned: 35,
                    taskTitle: task.0,
                    tag: task.1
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
        let hostingView = NSHostingView(rootView: view)
        hostingView.appearance = resolvedAppearance
        hostingView.frame = NSRect(origin: .zero, size: size)

        // Attach to an offscreen window (never ordered front) so SwiftUI lays out all layers cleanly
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

    private func saveScreenshot(_ data: Data, named fileName: String, to dir: URL) throws {
        try data.write(to: dir.appendingPathComponent(fileName))
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCaptureAllAppStoreRawScenarios() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["FOCUSBAR_CAPTURE_RAW"] == "1" else {
            throw XCTSkip("Set FOCUSBAR_CAPTURE_RAW=1 to capture raw App Store screenshots.")
        }

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("focusbar-raw", isDirectory: true)
        print("FOCUSBAR_RAW_OUT=\(outURL.path)")
        try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

        let container = makeInMemoryContainer()
        try seedRealisticData(container: container)
        let vm = makeTimerViewModel(container: container)

        // 2. Active Pomodoro Timer (mid-session ~18:42 remaining with visible progress arc)
        vm.startFocus(duration: 25)
        vm.timerService.remainingSeconds = 1122
        let activePng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 336, height: 530),
            opaqueBackground: .windowBackgroundColor
        )
        try saveScreenshot(activePng, named: "02-active-pomodoro.png", to: outURL)

        // 4. Floating Timer (Expanded Dial & Compact Pill) — active mid-session 18:42
        let floatingExpandedPng = try renderRetinaOffscreen(
            FloatingTimerView(
                timerViewModel: vm,
                widgetSize: .expanded,
                isLocked: false,
                onSelectSize: { _ in },
                onCycleSize: {},
                onToggleLock: {},
                onClose: {}
            )
            .modelContainer(container),
            size: FloatingWidgetSize.expanded.dimensions,
            opaqueBackground: nil
        )
        try saveScreenshot(floatingExpandedPng, named: "04-floating-timer.png", to: outURL)

        let floatingCompactPng = try renderRetinaOffscreen(
            FloatingTimerView(
                timerViewModel: vm,
                widgetSize: .compact,
                isLocked: false,
                onSelectSize: { _ in },
                onCycleSize: {},
                onToggleLock: {},
                onClose: {}
            )
            .modelContainer(container),
            size: FloatingWidgetSize.compact.dimensions,
            opaqueBackground: nil
        )
        try saveScreenshot(floatingCompactPng, named: "04b-floating-timer-compact.png", to: outURL)

        vm.stopCycle()

        // 1. Menu Bar Popover Ready (idle)
        let readyPng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 336, height: 530),
            opaqueBackground: .windowBackgroundColor
        )
        try saveScreenshot(readyPng, named: "01-menubar-ready.png", to: outURL)

        // 3. Break / Break Overlay (real active break overlay without preview banner)
        vm.selectSessionType(.shortBreak)
        vm.startFocus(duration: 5)
        vm.timerService.remainingSeconds = 264
        let overlayState = BreakOverlayState()
        overlayState.phase = .active
        overlayState.isPreview = false
        overlayState.strictness = .friction
        overlayState.canSnooze = true
        overlayState.physicalCue = "Look 20ft away · Stand up · Breathe"
        overlayState.earnedXP = 35
        let breakOverlayPng = try renderRetinaOffscreen(
            BreakOverlayView(
                timerViewModel: vm,
                overlayState: overlayState,
                onSnooze: {},
                onSkipBreak: {},
                onStartNextFocus: {},
                onStopCycle: {},
                onDismiss: {}
            )
            .modelContainer(container),
            size: CGSize(width: 680, height: 680),
            appearance: .darkAqua,
            opaqueBackground: NSColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
        )
        try saveScreenshot(breakOverlayPng, named: "03-break-overlay.png", to: outURL)
        vm.stopCycle()

        // 5. Statistics & Charts (full Focus by Hour chart, 16-week heatmap, single-row 5 KPIs)
        let statsPng = try renderRetinaOffscreen(
            StatsView(defaults: defaults)
                .modelContainer(container),
            size: CGSize(width: 780, height: 740),
            opaqueBackground: .windowBackgroundColor
        )
        try saveScreenshot(statsPng, named: "05-stats-charts.png", to: outURL)

        // 6. Achievements (clean row boundary, no half-sliced bottom cards)
        let achievementsPng = try renderRetinaOffscreen(
            AchievementsView()
                .modelContainer(container),
            size: CGSize(width: 720, height: 616),
            opaqueBackground: .windowBackgroundColor
        )
        try saveScreenshot(achievementsPng, named: "06-achievements.png", to: outURL)

        // 7. Settings (height >= minHeight 600 so top tabs & bottom toggle are unclipped)
        let settingsPng = try renderRetinaOffscreen(
            SettingsView(timerViewModel: vm, defaults: defaults)
                .modelContainer(container),
            size: CGSize(width: 640, height: 720),
            opaqueBackground: .windowBackgroundColor
        )
        try saveScreenshot(settingsPng, named: "07-settings.png", to: outURL)

        // 8. Onboarding (unclipped progress bar & non-truncated subtitle)
        let onboardingPng = try renderRetinaOffscreen(
            OnboardingContainerView(defaults: defaults)
                .modelContainer(container),
            size: CGSize(width: 480, height: 560),
            opaqueBackground: .windowBackgroundColor
        )
        try saveScreenshot(onboardingPng, named: "08-onboarding.png", to: outURL)

        try captureReadmeScreenshots(
            outURL: outURL,
            container: container,
            activePng: activePng,
            readyPng: readyPng,
            settingsPng: settingsPng
        )
    }

    private func captureReadmeScreenshots(
        outURL: URL,
        container: ModelContainer,
        activePng: Data,
        readyPng: Data,
        settingsPng: Data
    ) throws {
        let readmeURL = outURL.appendingPathComponent("readme", isDirectory: true)
        try FileManager.default.createDirectory(at: readmeURL, withIntermediateDirectories: true)

        try saveScreenshot(activePng, named: "menubar-active.png", to: readmeURL)
        try saveScreenshot(readyPng, named: "menubar-timer.png", to: readmeURL)
        try saveScreenshot(settingsPng, named: "settings.png", to: readmeURL)

        let ranges: [(StatsViewModel.TimeRange, String)] = [
            (.daily, "stats-today.png"),
            (.weekly, "stats-week.png"),
            (.monthly, "stats-month.png")
        ]
        for (range, fileName) in ranges {
            let png = try renderRetinaOffscreen(
                StatsView(defaults: defaults, initialTimeRange: range)
                    .modelContainer(container),
                size: CGSize(width: 780, height: 740),
                opaqueBackground: .windowBackgroundColor
            )
            try saveScreenshot(png, named: fileName, to: readmeURL)
        }

        let filters: [(AchievementsView.Filter, String)] = [
            (.all, "achievements-all.png"),
            (.unlocked, "achievements-unlocked.png"),
            (.locked, "achievements-locked.png")
        ]
        for (filter, fileName) in filters {
            let png = try renderRetinaOffscreen(
                AchievementsView(initialFilter: filter)
                    .modelContainer(container),
                size: CGSize(width: 720, height: 616),
                opaqueBackground: .windowBackgroundColor
            )
            try saveScreenshot(png, named: fileName, to: readmeURL)
        }
    }
}
