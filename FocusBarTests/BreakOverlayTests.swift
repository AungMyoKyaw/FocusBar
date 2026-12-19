import XCTest
import SwiftUI
import SwiftData
import AppKit
@testable import FocusBar

private struct MockCallSuppression: CallSuppressionChecking {
    let active: Bool
    func isCallOrScreenShareActive() -> Bool { active }
}

@MainActor
final class BreakOverlayTests: XCTestCase {
    private var testDefaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "BreakOverlayTests.\(UUID().uuidString)"
        testDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        testDefaults.set(0, forKey: UserDefaultsKeys.breakOverlayWarningSeconds)
        testDefaults.set(true, forKey: UserDefaultsKeys.breakOverlaySuppressInCalls)
        testDefaults.set(BreakOverlayStrictness.friction.rawValue, forKey: UserDefaultsKeys.breakOverlayStrictness)
    }

    override func tearDown() async throws {
        testDefaults.removePersistentDomain(forName: suiteName)
        testDefaults = nil
        try await super.tearDown()
    }

    func testStrictnessDisplayNames() {
        XCTAssertEqual(BreakOverlayStrictness.soft.rawValue, "soft")
        XCTAssertEqual(BreakOverlayStrictness.soft.displayName, "Soft")
        XCTAssertEqual(BreakOverlayStrictness.friction.rawValue, "friction")
        XCTAssertEqual(BreakOverlayStrictness.friction.displayName, "Friction")
        XCTAssertEqual(BreakOverlayStrictness.hardcore.rawValue, "hardcore")
        XCTAssertEqual(BreakOverlayStrictness.hardcore.displayName, "Hardcore")
    }

    func testGamificationLastEarnedXPSetOnCompletion() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Session.self, DailyStats.self, Achievement.self, configurations: config)
        let context = ModelContext(container)
        let gamification = GamificationViewModel(defaults: testDefaults)
        let notificationService = NotificationService()

        XCTAssertEqual(gamification.lastEarnedXP, 0)
        gamification.processSessionComplete(
            sessionType: .pomodoro,
            durationSeconds: 1500,
            dailyPomodoros: 1,
            modelContext: context,
            notificationService: notificationService
        )
        XCTAssertGreaterThan(gamification.lastEarnedXP, 0)
        XCTAssertEqual(testDefaults.integer(forKey: UserDefaultsKeys.currentXP), gamification.currentXP)
    }

    func testCallSuppressionSkipsOverlayAndReturnsFalse() {
        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: true),
            defaults: testDefaults
        )
        let timerVM = TimerViewModel()
        let triggered = controller.triggerBreakAfterFocus(viewModel: timerVM)

        XCTAssertFalse(triggered)
        XCTAssertFalse(controller.isOverlayActive)
        controller.cancelPending()
    }

    func testPreviewOverlayDoesNotMutateRealTimerState() {
        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: false),
            defaults: testDefaults
        )
        let timerVM = TimerViewModel()
        XCTAssertEqual(timerVM.timerState, .idle)

        controller.presentPreviewOverlay(viewModel: timerVM)
        XCTAssertTrue(controller.isOverlayActive)
        XCTAssertTrue(controller.state.isPreview)
        XCTAssertEqual(timerVM.timerState, .idle)

        controller.dismiss()
        XCTAssertFalse(controller.isOverlayActive)
        XCTAssertFalse(controller.state.isPreview)
        XCTAssertEqual(timerVM.timerState, .idle)
    }

    func testSnoozeEnforcesMaxOnePerSession() {
        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: false),
            defaults: testDefaults
        )
        let timerVM = TimerViewModel()

        XCTAssertTrue(controller.snoozeBreak(viewModel: timerVM))
        XCTAssertEqual(controller.snoozesUsedThisSession, 1)
        XCTAssertFalse(controller.state.canSnooze)
        XCTAssertFalse(controller.snoozeBreak(viewModel: timerVM))
        XCTAssertEqual(controller.snoozesUsedThisSession, 1)

        controller.cancelPending()
    }

    func testSettingsViewModelPersistsAndAppliesPresets() {
        let vm = SettingsViewModel(defaults: testDefaults)
        vm.applyPreset(TimerPreset(name: "Deep 50/10", focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20))
        XCTAssertEqual(vm.pomodoroDuration, 50)
        XCTAssertEqual(vm.shortBreakDuration, 10)
        XCTAssertEqual(vm.longBreakDuration, 20)
        XCTAssertEqual(testDefaults.integer(forKey: UserDefaultsKeys.pomodoroDuration), 50)

        vm.breakOverlayEnabled = false
        XCTAssertFalse(testDefaults.bool(forKey: UserDefaultsKeys.breakOverlayEnabled))
    }

    func testDistractionGuardUpdatesBlockedIDsDynamically() {
        let guardService = DistractionGuardService()
        guardService.startMonitoring(blockedBundleIDs: ["com.example.one"])
        XCTAssertTrue(guardService.isMonitoring)
        XCTAssertEqual(guardService.blockedBundleIDs, ["com.example.one"])

        guardService.startMonitoring(blockedBundleIDs: ["com.example.two"])
        XCTAssertTrue(guardService.isMonitoring)
        XCTAssertEqual(guardService.blockedBundleIDs, ["com.example.two"])

        guardService.startMonitoring(blockedBundleIDs: [])
        XCTAssertFalse(guardService.isMonitoring)
    }

    func testShowBreakCompleteAutoStartNextSetsPhaseAndStopCycleDismissesOverlay() {
        testDefaults.set(10, forKey: UserDefaultsKeys.breakOverlayWarningSeconds)
        testDefaults.set(true, forKey: UserDefaultsKeys.breakOverlayEnabled)

        let controller = BreakOverlayController(
            callSuppression: MockCallSuppression(active: false),
            defaults: testDefaults
        )
        let timerService = TimerService(defaults: testDefaults, debounceInterval: 0)
        let timerVM = TimerViewModel(
            timerService: timerService,
            breakOverlayController: controller,
            defaults: testDefaults
        )
        timerService.completedPomodorosInCycle = 2
        timerVM.selectSessionType(.shortBreak)
        controller.presentFullScreenOverlay(viewModel: timerVM)

        XCTAssertTrue(controller.isOverlayActive)
        controller.showBreakComplete(viewModel: timerVM, autoStartNext: true)
        XCTAssertEqual(controller.state.phase, .completed(10))
        XCTAssertTrue(controller.state.autoStartNextOnComplete)

        timerVM.stopCycle()
        XCTAssertFalse(controller.isOverlayActive)
        XCTAssertFalse(controller.state.autoStartNextOnComplete)
        XCTAssertEqual(timerVM.timerState, .idle)
        XCTAssertEqual(timerVM.currentSessionType, .pomodoro)
        XCTAssertEqual(timerVM.completedPomodorosInCycle, 2)
    }

    private func makeOffscreenHoldWindow(
        holdDuration: TimeInterval = 0.2,
        onSkipBreak: @escaping () -> Void
    ) -> (NSWindow, NSPoint) {
        let size = NSSize(width: 400, height: 240)
        let rect = NSRect(origin: NSPoint(x: -5000, y: -5000), size: size)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.alphaValue = 0
        window.isReleasedWhenClosed = false

        let hostingView = BreakOverlayHostingView(
            rootView: ZStack {
                Color.black
                HoldToSkipButton(
                    accent: .green,
                    holdDuration: holdDuration,
                    onSkipBreak: onSkipBreak
                )
            }
            .frame(width: size.width, height: size.height)
        )
        hostingView.sizingOptions = []
        hostingView.frame = NSRect(origin: .zero, size: size)
        window.contentView = hostingView
        window.orderBack(nil)
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return (window, NSPoint(x: size.width / 2, y: size.height / 2))
    }

    private func makeMouseEvent(
        type: NSEvent.EventType,
        location: NSPoint,
        windowNumber: Int,
        pressure: Float
    ) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type,
                location: location,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: pressure
            )
        )
    }

    private func findSkipAccessibilityButton(in view: NSView) -> NSView? {
        if view.isAccessibilityElement(), view.accessibilityLabel() == "Skip break" {
            return view
        }
        for subview in view.subviews {
            if let found = findSkipAccessibilityButton(in: subview) {
                return found
            }
        }
        return nil
    }

    func testHoldToSkipCompletesOnNonKeyWindowWithJitter() throws {
        var skipCount = 0
        let (window, center) = makeOffscreenHoldWindow(holdDuration: 0.2) {
            skipCount += 1
        }
        defer { window.close() }

        XCTAssertFalse(window.isKeyWindow)
        let down = try makeMouseEvent(type: .leftMouseDown, location: center, windowNumber: window.windowNumber, pressure: 1.0)
        window.sendEvent(down)

        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        let jitterPoint = NSPoint(x: center.x + 8, y: center.y + 4)
        let drag = try makeMouseEvent(type: .leftMouseDragged, location: jitterPoint, windowNumber: window.windowNumber, pressure: 1.0)
        window.sendEvent(drag)

        RunLoop.main.run(until: Date().addingTimeInterval(0.28))
        let up = try makeMouseEvent(type: .leftMouseUp, location: jitterPoint, windowNumber: window.windowNumber, pressure: 0.0)
        window.sendEvent(up)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(skipCount, 1)
    }

    func testHoldToSkipCancelsOnEarlyRelease() throws {
        var skipCount = 0
        let (window, center) = makeOffscreenHoldWindow(holdDuration: 0.2) {
            skipCount += 1
        }
        defer { window.close() }

        let down = try makeMouseEvent(type: .leftMouseDown, location: center, windowNumber: window.windowNumber, pressure: 1.0)
        window.sendEvent(down)
        RunLoop.main.run(until: Date().addingTimeInterval(0.07))

        let up = try makeMouseEvent(type: .leftMouseUp, location: center, windowNumber: window.windowNumber, pressure: 0.0)
        window.sendEvent(up)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))

        XCTAssertEqual(skipCount, 0)
    }

    func testHoldToSkipCancelsWhenDraggedOutside() throws {
        var skipCount = 0
        let (window, center) = makeOffscreenHoldWindow(holdDuration: 0.2) {
            skipCount += 1
        }
        defer { window.close() }

        let down = try makeMouseEvent(type: .leftMouseDown, location: center, windowNumber: window.windowNumber, pressure: 1.0)
        window.sendEvent(down)
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))

        let outside = NSPoint(x: 5, y: 5)
        let drag = try makeMouseEvent(type: .leftMouseDragged, location: outside, windowNumber: window.windowNumber, pressure: 1.0)
        window.sendEvent(drag)
        RunLoop.main.run(until: Date().addingTimeInterval(0.28))

        let up = try makeMouseEvent(type: .leftMouseUp, location: outside, windowNumber: window.windowNumber, pressure: 0.0)
        window.sendEvent(up)

        XCTAssertEqual(skipCount, 0)
    }

    func testHoldToSkipAccessibilityPressTriggersSkip() throws {
        var skipCount = 0
        let (window, _) = makeOffscreenHoldWindow(holdDuration: 0.2) {
            skipCount += 1
        }
        defer { window.close() }

        let contentView = try XCTUnwrap(window.contentView)
        let skipButton = try XCTUnwrap(findSkipAccessibilityButton(in: contentView))
        XCTAssertEqual(skipButton.accessibilityRole(), .button)
        XCTAssertTrue(skipButton.accessibilityPerformPress())
        XCTAssertEqual(skipCount, 1)
    }
}
