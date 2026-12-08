import Foundation

@MainActor
final class IdleMonitorService {
    var onReturnFromIdle: ((Int) -> Void)?

    private let idleSecondsProvider: () -> TimeInterval
    nonisolated(unsafe) private var timer: Timer?
    private var currentThresholdMinutes: Int?
    private var wasIdleBeyondThreshold = false
    private var maxObservedIdleSeconds: TimeInterval = 0

    init(idleSecondsProvider: @escaping () -> TimeInterval = SystemIdleTime.seconds) {
        self.idleSecondsProvider = idleSecondsProvider
    }

    func startMonitoring(thresholdMinutes: Int) {
        let clamped = max(1, thresholdMinutes)
        if timer != nil && currentThresholdMinutes == clamped {
            return
        }
        stopMonitoring()
        currentThresholdMinutes = clamped
        let thresholdSeconds = TimeInterval(clamped * 60)
        wasIdleBeyondThreshold = false
        maxObservedIdleSeconds = 0

        timer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkIdle(thresholdSeconds: thresholdSeconds)
            }
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        currentThresholdMinutes = nil
        wasIdleBeyondThreshold = false
        maxObservedIdleSeconds = 0
    }

    func checkIdle(thresholdSeconds: TimeInterval) {
        let idle = idleSecondsProvider()
        if idle >= thresholdSeconds {
            wasIdleBeyondThreshold = true
            maxObservedIdleSeconds = max(maxObservedIdleSeconds, idle)
        } else if wasIdleBeyondThreshold {
            let awaySeconds = Int(maxObservedIdleSeconds)
            wasIdleBeyondThreshold = false
            maxObservedIdleSeconds = 0
            onReturnFromIdle?(awaySeconds)
        }
    }

    deinit {
        timer?.invalidate()
    }
}
