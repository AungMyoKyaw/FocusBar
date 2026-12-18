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
}
