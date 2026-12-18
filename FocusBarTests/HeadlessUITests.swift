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
    private func renderOffscreen<V: View>(_ view: V, size: CGSize) -> NSBitmapImageRep {
        let hostingView = NSHostingView(rootView: view)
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

        renderOffscreen(
            OnboardingContainerView(defaults: defaults)
                .modelContainer(container),
            size: CGSize(width: 480, height: 560)
        )

        vm.advanceToNext()
        XCTAssertEqual(vm.currentStep, .permissions)

        vm.advanceToNext()
        XCTAssertEqual(vm.currentStep, .ready)
        XCTAssertTrue(vm.isComplete)

        vm.completeOnboarding()
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsKeys.hasCompletedOnboarding))
    }

    func testMenuBarPopoverRendersAcrossTimerLifecycleOffscreen() {
        let container = makeInMemoryContainer()
        let vm = makeTimerViewModel(container: container)

        XCTAssertEqual(vm.timerState, .idle)
        renderOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 340, height: 520)
        )

        vm.startFocus(duration: 25)
        XCTAssertEqual(vm.timerState, .running)
        renderOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 340, height: 520)
        )

        vm.pause()
        XCTAssertEqual(vm.timerState, .paused)
        renderOffscreen(
            MenuBarView(timerViewModel: vm)
                .modelContainer(container),
            size: CGSize(width: 340, height: 520)
        )

        vm.togglePauseResume()
        XCTAssertEqual(vm.timerState, .running)

        vm.stopCycle()
        XCTAssertEqual(vm.timerState, .idle)
    }

    func testSettingsStatsAndAchievementsRenderOffscreen() throws {
        let container = makeInMemoryContainer()
        let vm = makeTimerViewModel(container: container)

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

        renderOffscreen(
            SettingsView(timerViewModel: vm, defaults: defaults)
                .modelContainer(container),
            size: CGSize(width: 600, height: 480)
        )

        renderOffscreen(
            StatsView(defaults: defaults)
                .modelContainer(container),
            size: CGSize(width: 720, height: 560)
        )

        renderOffscreen(
            AchievementsView()
                .modelContainer(container),
            size: CGSize(width: 680, height: 520)
        )
    }

    func testFloatingTimerAndBreakOverlayViewsRenderOffscreen() {
        let container = makeInMemoryContainer()
        let vm = makeTimerViewModel(container: container)
        vm.startFocus(duration: 25)

        for size in FloatingWidgetSize.allCases {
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
                size: CGSize(width: 240, height: 110)
            )
        }

        let overlayState = BreakOverlayState()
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

        vm.stopCycle()
    }
}
