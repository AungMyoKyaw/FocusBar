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
        defaults = UserDefaults(suiteName: suiteName)!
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
        defaults.set(Date(), forKey: UserDefaultsKeys.lastStreakDate)
        defaults.set(1, forKey: UserDefaultsKeys.streakFreezesRemaining)
        defaults.set(4, forKey: UserDefaultsKeys.dailyGoal)
        defaults.set("Ship FocusBar 3.0", forKey: UserDefaultsKeys.quickTaskTitle)
        defaults.set("Coding", forKey: UserDefaultsKeys.quickTaskTag)

        let calendar = Calendar.current
        let now = Date()
        let tasks = [
            ("Ship FocusBar 3.0", "Coding"),
            ("Refine Chronograph Dial", "Design"),
            ("Write Release Notes", "Writing"),
            ("SwiftData Query Audit", "Coding"),
            ("App Store Metadata", "Planning"),
            ("Study Combine Timers", "Study")
        ]
        let countsByDayOffset = [5, 4, 6, 3, 5, 4, 2, 5, 4, 6, 3, 4, 5, 4]

        for (dayOffset, count) in countsByDayOffset.enumerated() {
            guard let dayDate = calendar.date(byAdding: .day, value: -dayOffset, to: now) else { continue }
            let startOfDay = calendar.startOfDay(for: dayDate)
            var totalMinutes = 0
            var totalXP = 0

            for idx in 0..<count {
                let hour = 9 + (idx * 2) % 10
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
                streakMaintained: true,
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
        appearance: NSAppearance.Name = .aqua
    ) throws -> Data {
        let hostingView = NSHostingView(rootView: view)
        hostingView.appearance = NSAppearance(named: appearance)
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.layoutSubtreeIfNeeded()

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
        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "AppStoreScreenshotCaptureTests", code: 2)
        }
        return pngData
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

        // 1. Menu Bar Popover Ready (idle)
        let readyPng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container)
                .background(Color(nsColor: .windowBackgroundColor)),
            size: CGSize(width: 340, height: 530)
        )
        try readyPng.write(to: outURL.appendingPathComponent("01-menubar-ready.png"))

        // 2. Active Pomodoro Timer
        vm.startFocus(duration: 25)
        let activePng = try renderRetinaOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container)
                .background(Color(nsColor: .windowBackgroundColor)),
            size: CGSize(width: 340, height: 530)
        )
        try activePng.write(to: outURL.appendingPathComponent("02-active-pomodoro.png"))

        // 3. Break / Break Overlay
        let overlayState = BreakOverlayState()
        overlayState.phase = .active
        overlayState.isPreview = true
        overlayState.previewTotalSeconds = 300
        overlayState.previewRemainingSeconds = 264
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
            size: CGSize(width: 1280, height: 800),
            appearance: .darkAqua
        )
        try breakOverlayPng.write(to: outURL.appendingPathComponent("03-break-overlay.png"))

        // 4. Floating Timer (Expanded Dial & Compact Pill)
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
            size: FloatingWidgetSize.expanded.dimensions
        )
        try floatingExpandedPng.write(to: outURL.appendingPathComponent("04-floating-timer.png"))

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
            size: FloatingWidgetSize.compact.dimensions
        )
        try floatingCompactPng.write(to: outURL.appendingPathComponent("04b-floating-timer-compact.png"))

        vm.stopCycle()

        // 5. Statistics & Charts
        let statsPng = try renderRetinaOffscreen(
            StatsView(defaults: defaults)
                .modelContainer(container)
                .background(Color(nsColor: .windowBackgroundColor)),
            size: CGSize(width: 760, height: 620)
        )
        try statsPng.write(to: outURL.appendingPathComponent("05-stats-charts.png"))

        // 6. Achievements
        let achievementsPng = try renderRetinaOffscreen(
            AchievementsView()
                .modelContainer(container)
                .background(Color(nsColor: .windowBackgroundColor)),
            size: CGSize(width: 720, height: 580)
        )
        try achievementsPng.write(to: outURL.appendingPathComponent("06-achievements.png"))

        // 7. Settings
        let settingsPng = try renderRetinaOffscreen(
            SettingsView(timerViewModel: vm, defaults: defaults)
                .modelContainer(container)
                .background(Color(nsColor: .windowBackgroundColor)),
            size: CGSize(width: 640, height: 560)
        )
        try settingsPng.write(to: outURL.appendingPathComponent("07-settings.png"))

        // 8. Onboarding
        let onboardingPng = try renderRetinaOffscreen(
            OnboardingContainerView(defaults: defaults)
                .modelContainer(container)
                .background(Color(nsColor: .windowBackgroundColor)),
            size: CGSize(width: 480, height: 560)
        )
        try onboardingPng.write(to: outURL.appendingPathComponent("08-onboarding.png"))
    }
}
