import Foundation
import CoreGraphics

@MainActor
protocol AutoStartGuardChecking {
    var isScreenLocked: Bool { get }
    func currentIdleSeconds() -> TimeInterval
    func canAutoStart(
        nextType: SessionType,
        completedAfterWake: Bool,
        previousBreakSeconds: Int
    ) -> Bool
    func isGhostAutoStartedFocus(
        wasAutoStarted: Bool,
        durationSeconds: Int
    ) -> Bool
}

@MainActor
final class AutoStartGuardService: AutoStartGuardChecking {
    static let postBreakGraceIdleSeconds = 300

    private(set) var isScreenLocked: Bool = false
    private let idleSecondsProvider: () -> TimeInterval
    private let distributedCenter: DistributedNotificationCenter
    nonisolated(unsafe) private var lockObserver: NSObjectProtocol?
    nonisolated(unsafe) private var unlockObserver: NSObjectProtocol?

    init(
        distributedCenter: DistributedNotificationCenter = .default(),
        idleSecondsProvider: @escaping () -> TimeInterval = AutoStartGuardService.systemIdleSeconds
    ) {
        self.distributedCenter = distributedCenter
        self.idleSecondsProvider = idleSecondsProvider

        lockObserver = distributedCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isScreenLocked = true
            }
        }

        unlockObserver = distributedCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isScreenLocked = false
            }
        }
    }

    deinit {
        if let lockObserver {
            distributedCenter.removeObserver(lockObserver)
        }
        if let unlockObserver {
            distributedCenter.removeObserver(unlockObserver)
        }
    }

    nonisolated static func systemIdleSeconds() -> TimeInterval {
        SystemIdleTime.seconds()
    }

    func currentIdleSeconds() -> TimeInterval {
        idleSecondsProvider()
    }

    func canAutoStart(
        nextType: SessionType,
        completedAfterWake: Bool,
        previousBreakSeconds: Int
    ) -> Bool {
        guard !isScreenLocked else { return false }
        guard !completedAfterWake else { return false }
        if nextType == .pomodoro {
            let maxAllowedIdle = Double(max(0, previousBreakSeconds) + Self.postBreakGraceIdleSeconds)
            if currentIdleSeconds() > maxAllowedIdle {
                return false
            }
        }
        return true
    }

    func isGhostAutoStartedFocus(
        wasAutoStarted: Bool,
        durationSeconds: Int
    ) -> Bool {
        guard wasAutoStarted, durationSeconds > 0 else { return false }
        return currentIdleSeconds() >= Double(durationSeconds)
    }

    func setScreenLocked(_ locked: Bool) {
        isScreenLocked = locked
    }
}
