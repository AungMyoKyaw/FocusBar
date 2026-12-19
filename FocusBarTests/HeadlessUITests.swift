import XCTest
import SwiftUI
import SwiftData
import AppKit
@testable import FocusBar

@MainActor
final class HeadlessUITests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "HeadlessUITests.\(UUID().uuidString)"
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
        let vm = TimerViewModel(
            timerService: timerService,
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = container.mainContext
        return vm
    }

    /// Renders a SwiftUI view offscreen without creating a visible window or stealing focus.
    @discardableResult
    private func renderOffscreen<V: View>(
        _ view: V,
        size: CGSize,
        appearance: NSAppearance.Name = .aqua
    ) -> NSBitmapImageRep {
        let hostingView = NSHostingView(rootView: view)
        hostingView.appearance = NSAppearance(named: appearance)
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.layoutSubtreeIfNeeded()

        XCTAssertGreaterThan(hostingView.bounds.width, 0)
        XCTAssertGreaterThan(hostingView.bounds.height, 0)

        guard let rep = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else {
            XCTFail("Failed to allocate bitmap image rep")
            return NSBitmapImageRep()
        }
        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)

        XCTAssertGreaterThanOrEqual(rep.pixelsWide, Int(size.width))
        XCTAssertGreaterThanOrEqual(rep.pixelsHigh, Int(size.height))
        XCTAssertEqual(rep.size.width, size.width, accuracy: 0.5)
        XCTAssertEqual(rep.size.height, size.height, accuracy: 0.5)
        return rep
    }

    func testOnboardingViewsRenderOffscreenAndViewModelCompletes() {
        let container = makeInMemoryContainer()
        let vm = OnboardingViewModel(defaults: defaults)
        XCTAssertEqual(vm.currentStep, .welcome)
        XCTAssertFalse(vm.isComplete)

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            renderOffscreen(
                OnboardingContainerView(defaults: defaults)
                    .modelContainer(container),
                size: CGSize(width: 480, height: 560),
                appearance: appearance
            )
        }

        vm.advanceToNext()
        XCTAssertEqual(vm.currentStep, .permissions)

        vm.advanceToNext()
        XCTAssertEqual(vm.currentStep, .ready)
        XCTAssertTrue(vm.isComplete)

        vm.completeOnboarding()
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsKeys.hasCompletedOnboarding))
    }

    func testMenuBarPopoverRendersAcrossTimerLifecycleAndBannersOffscreen() {
        let container = makeInMemoryContainer()
        let vm = makeTimerViewModel(container: container)

        XCTAssertEqual(vm.timerState, .idle)
        vm.upcomingMeeting = UpcomingMeeting(title: "Design Sync", startDate: Date().addingTimeInterval(25 * 60))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            renderOffscreen(
                MenuBarView(timerViewModel: vm)
                    .modelContainer(container),
                size: CGSize(width: 340, height: 560),
                appearance: appearance
            )
        }

        vm.upcomingMeeting = nil
        vm.startFocus(duration: 25)
        vm.pendingIdleTrimSeconds = 320
        vm.currentError = .dataError("Test banner")
        XCTAssertEqual(vm.timerState, .running)
        renderOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 340, height: 580)
        )

        vm.clearError()
        vm.dismissIdlePrompt()
        vm.pause()
        XCTAssertEqual(vm.timerState, .paused)
        vm.completedReminderPrompt = ReminderItem(id: "r1", title: "Ship v3.0.1", listName: "Work", isCompleted: false)
        renderOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 340, height: 560)
        )

        vm.dismissReminderPrompt()
        vm.timerService.isOvertime = true
        vm.timerService.overtimeSeconds = 75
        renderOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 340, height: 520),
            appearance: .darkAqua
        )

        vm.togglePauseResume()
        vm.stopCycle()
        XCTAssertEqual(vm.timerState, .idle)
    }

    func testSettingsAllTabsAppPickerStatsAndAchievementsRenderOffscreen() throws {
        let container = makeInMemoryContainer()
        let vm = makeTimerViewModel(container: container)

        // Empty StatsView render
        renderOffscreen(
            StatsView(defaults: defaults)
                .modelContainer(container),
            size: CGSize(width: 720, height: 560)
        )

        let session = Session(
            startTime: Date(),
            duration: 1500,
            type: .pomodoro,
            completed: true,
            xpEarned: 25,
            taskTitle: "Headless UI Audit"
        )
        container.mainContext.insert(session)
        try container.mainContext.save()

        for tab in SettingsView.SettingsTab.allCases {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                renderOffscreen(
                    SettingsView(timerViewModel: vm, defaults: defaults, initialTab: tab)
                        .modelContainer(container),
                    size: CGSize(width: 600, height: 640),
                    appearance: appearance
                )
            }
        }

        renderOffscreen(
            DistractionAppPickerSheet(blockedBundleIDs: .constant("com.apple.Safari")),
            size: CGSize(width: 440, height: 460)
        )

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            renderOffscreen(
                StatsView(defaults: defaults)
                    .modelContainer(container),
                size: CGSize(width: 720, height: 600),
                appearance: appearance
            )

            renderOffscreen(
                AchievementsView()
                    .modelContainer(container),
                size: CGSize(width: 680, height: 560),
                appearance: appearance
            )
        }
    }

    func testFloatingTimerAndBreakOverlayVariantsRenderOffscreen() {
        let container = makeInMemoryContainer()
        let vm = makeTimerViewModel(container: container)
        vm.startFocus(duration: 25)

        for size in FloatingWidgetSize.allCases {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                renderOffscreen(
                    FloatingTimerView(
                        timerViewModel: vm,
                        widgetSize: size,
                        isLocked: false,
                        onSelectSize: { _ in },
                        onCycleSize: {},
                        onToggleLock: {},
                        onClose: {}
                    )
                    .modelContainer(container),
                    size: size.dimensions,
                    appearance: appearance
                )
            }
        }

        let overlayState = BreakOverlayState()
        for strictness in BreakOverlayStrictness.allCases {
            overlayState.phase = .active
            overlayState.strictness = strictness
            renderOffscreen(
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
                size: CGSize(width: 1280, height: 800)
            )
        }

        overlayState.phase = .completed(8)
        overlayState.autoStartNextOnComplete = true
        renderOffscreen(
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

        for phase in [BreakOverlayState.Phase.warning(10), .focusCountdown(5)] {
            overlayState.phase = phase
            renderOffscreen(
                TransitionCountdownPillView(
                    timerViewModel: vm,
                    overlayState: overlayState,
                    onStartNow: {},
                    onSnooze: {},
                    onStop: {}
                ),
                size: CGSize(width: 396, height: 54)
            )
        }

        vm.stopCycle()
    }

    @discardableResult
    private func renderOffscreenOpaque<V: View>(
        _ view: V,
        size: CGSize,
        appearance: NSAppearance.Name
    ) -> NSBitmapImageRep {
        let bgColor: NSColor = appearance == .darkAqua
            ? NSColor(calibratedWhite: 0.12, alpha: 1.0)
            : NSColor(calibratedWhite: 0.96, alpha: 1.0)
        return renderOffscreen(
            view
                .background(Color(nsColor: bgColor))
                .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light),
            size: size,
            appearance: appearance
        )
    }

    func testMainWindowRendersAcrossSectionsAndAppearancesOffscreen() throws {
        let container = makeInMemoryContainer()
        let vm = makeTimerViewModel(container: container)

        struct SeedEntry {
            let daysAgo: Int
            let count: Int
            let title: String
            let tag: String
        }
        let sessionCounts: [SeedEntry] = [
            SeedEntry(daysAgo: 0, count: 4, title: "Ship Main Window", tag: "Coding"),
            SeedEntry(daysAgo: 1, count: 2, title: "Fix Break Overlay", tag: "Coding"),
            SeedEntry(daysAgo: 2, count: 5, title: "Design System Audit", tag: "Design"),
            SeedEntry(daysAgo: 4, count: 1, title: "Sprint Notes", tag: "Writing"),
            SeedEntry(daysAgo: 6, count: 3, title: "Code Review", tag: "Coding"),
            SeedEntry(daysAgo: 10, count: 2, title: "Architecture Doc", tag: "Writing"),
            SeedEntry(daysAgo: 14, count: 6, title: "Deep Focus Sprint", tag: "Coding"),
            SeedEntry(daysAgo: 21, count: 3, title: "Heatmap Upgrade", tag: "Design"),
            SeedEntry(daysAgo: 35, count: 2, title: "Weekly Planning", tag: "Planning")
        ]
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for entry in sessionCounts {
            if let day = cal.date(byAdding: .day, value: -entry.daysAgo, to: today) {
                for idx in 0..<entry.count {
                    let start = cal.date(byAdding: .hour, value: 9 + (idx % 8), to: day) ?? day
                    let session = Session(
                        startTime: start,
                        duration: 1500,
                        type: .pomodoro,
                        completed: true,
                        xpEarned: 25,
                        taskTitle: entry.title,
                        tag: entry.tag
                    )
                    container.mainContext.insert(session)
                }
            }
        }
        try container.mainContext.save()

        for section in MainWindowSection.allCases {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                renderOffscreenOpaque(
                    MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: section)
                        .modelContainer(container),
                    size: CGSize(width: 1040, height: 680),
                    appearance: appearance
                )
            }
        }

        renderOffscreenOpaque(
            MainWindowView(timerViewModel: vm, defaults: defaults, initialSection: .statistics)
                .modelContainer(container),
            size: CGSize(width: 990, height: 600),
            appearance: .darkAqua
        )

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            renderOffscreenOpaque(
                MenuBarView(timerViewModel: vm)
                    .modelContainer(container),
                size: CGSize(width: 352, height: 560),
                appearance: appearance
            )

            let pillState = BreakOverlayState()
            pillState.phase = .warning(10)
            pillState.canSnooze = true
            renderOffscreen(
                TransitionCountdownPillView(
                    timerViewModel: vm,
                    overlayState: pillState,
                    onStartNow: {},
                    onSnooze: {},
                    onStop: {}
                ),
                size: CGSize(width: 396, height: 54),
                appearance: appearance
            )

            let overlayState = BreakOverlayState()
            overlayState.phase = .active
            overlayState.strictness = .friction
            overlayState.canSnooze = true
            renderOffscreen(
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
                size: CGSize(width: 820, height: 620),
                appearance: appearance
            )
        }
    }
}
