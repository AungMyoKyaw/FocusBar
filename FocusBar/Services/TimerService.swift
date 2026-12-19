import Foundation
import AppKit

nonisolated enum TimerState: Equatable, Sendable {
    case idle
    case running
    case paused
}

nonisolated struct SessionCompletionContext: Equatable, Sendable {
    let sessionType: SessionType
    let durationSeconds: Int
    let baseDurationSeconds: Int
    let overtimeSeconds: Int
    let wasAutoStarted: Bool
    let completedAfterWake: Bool

    init(
        sessionType: SessionType,
        durationSeconds: Int,
        baseDurationSeconds: Int? = nil,
        overtimeSeconds: Int = 0,
        wasAutoStarted: Bool,
        completedAfterWake: Bool
    ) {
        self.sessionType = sessionType
        self.durationSeconds = durationSeconds
        self.baseDurationSeconds = baseDurationSeconds ?? durationSeconds
        self.overtimeSeconds = overtimeSeconds
        self.wasAutoStarted = wasAutoStarted
        self.completedAfterWake = completedAfterWake
    }
}

@Observable
final class TimerService {
    var state: TimerState = .idle
    var remainingSeconds: Int = 0
    var currentSessionType: SessionType = .pomodoro
    var completedPomodorosInCycle: Int = 0
    var isOvertime: Bool = false
    var overtimeSeconds: Int = 0
    private(set) var totalDurationSeconds: Int = 0
    private(set) var wasAutoStarted: Bool = false
    private(set) var completedAfterWake: Bool = false

    var onSessionComplete: ((SessionCompletionContext) -> Void)?
    var onOvertimeStart: ((SessionType) -> Void)?
    var onTick: ((Int) -> Void)?

    private var sessionStartDate: Date?
    private var pausedRemainingSeconds: Int = 0
    @ObservationIgnored nonisolated(unsafe) private var timer: Timer?

    private let defaults: UserDefaults
    private let debounceInterval: TimeInterval
    private let clock: () -> Date
    private var lastStateChangeDate: Date = .distantPast
    @ObservationIgnored nonisolated(unsafe) private var sleepObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?

    init(
        defaults: UserDefaults = .standard,
        debounceInterval: TimeInterval = 0.3,
        clock: @escaping () -> Date = { Date() }
    ) {
        self.defaults = defaults
        self.debounceInterval = debounceInterval
        self.clock = clock
        setupSleepWakeObservers()
    }

    deinit {
        timer?.invalidate()
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    var estimatedEndDate: Date? {
        guard state == .running, !isOvertime else { return nil }
        if let sessionStartDate {
            return sessionStartDate.addingTimeInterval(TimeInterval(totalDurationSeconds))
        }
        return clock().addingTimeInterval(TimeInterval(remainingSeconds))
    }

    func start(duration: Int? = nil, autoStarted: Bool = false) {
        let now = clock()
        guard now.timeIntervalSince(lastStateChangeDate) >= debounceInterval else {
            LoggingService.logDebug("Rapid input ignored for start", category: .timer)
            return
        }
        lastStateChangeDate = now

        switch state {
        case .idle:
            let durationMinutes = duration ?? durationForCurrentType()
            totalDurationSeconds = max(1, durationMinutes) * 60
            remainingSeconds = totalDurationSeconds
            isOvertime = false
            overtimeSeconds = 0
            wasAutoStarted = autoStarted
            completedAfterWake = false
            sessionStartDate = now
            state = .running
            LoggingService.logInfo("Timer started for \(currentSessionType) (\(durationMinutes) min, autoStarted: \(autoStarted))", category: .timer)
            startTimer()

        case .paused:
            if !autoStarted {
                wasAutoStarted = false
            }
            if isOvertime {
                sessionStartDate = now.addingTimeInterval(-Double(totalDurationSeconds + overtimeSeconds))
            } else {
                let elapsed = totalDurationSeconds - pausedRemainingSeconds
                sessionStartDate = now.addingTimeInterval(-Double(elapsed))
            }
            state = .running
            LoggingService.logInfo("Timer resumed for \(currentSessionType)", category: .timer)
            startTimer()

        case .running:
            break
        }
    }

    func pause() {
        guard state == .running else { return }
        let now = clock()
        guard now.timeIntervalSince(lastStateChangeDate) >= debounceInterval else {
            LoggingService.logDebug("Rapid input ignored for pause", category: .timer)
            return
        }
        lastStateChangeDate = now
        pausedRemainingSeconds = remainingSeconds
        state = .paused
        LoggingService.logInfo("Timer paused for \(currentSessionType)", category: .timer)
        stopTimer()
    }

    func reset(force: Bool = false) {
        let now = clock()
        if !force {
            guard now.timeIntervalSince(lastStateChangeDate) >= debounceInterval else {
                LoggingService.logDebug("Rapid input ignored for reset", category: .timer)
                return
            }
        }
        lastStateChangeDate = now
        LoggingService.logInfo("Timer reset for \(currentSessionType)", category: .timer)
        stopTimer()
        state = .idle
        remainingSeconds = 0
        isOvertime = false
        overtimeSeconds = 0
        sessionStartDate = nil
        totalDurationSeconds = 0
        wasAutoStarted = false
        completedAfterWake = false
    }

    func stopToFocus() {
        LoggingService.logInfo("Timer stopped to focus from \(currentSessionType) (cycle: \(completedPomodorosInCycle))", category: .timer)
        stopTimer()
        state = .idle
        remainingSeconds = 0
        isOvertime = false
        overtimeSeconds = 0
        sessionStartDate = nil
        totalDurationSeconds = 0
        wasAutoStarted = false
        completedAfterWake = false
        currentSessionType = .pomodoro
    }

    func skip() {
        let skippedType = currentSessionType
        LoggingService.logInfo("Timer skipped for \(skippedType)", category: .timer)
        stopTimer()
        state = .idle
        remainingSeconds = 0
        isOvertime = false
        overtimeSeconds = 0
        sessionStartDate = nil
        totalDurationSeconds = 0
        wasAutoStarted = false
        completedAfterWake = false
        advanceToNextSession()
    }

    func extendActiveSession(by deltaMinutes: Int) {
        guard state != .idle, !isOvertime else { return }
        let deltaSeconds = deltaMinutes * 60
        let minAllowedTotal: Int
        if state == .running, let startDate = sessionStartDate {
            let elapsed = max(0, Int(clock().timeIntervalSince(startDate)))
            minAllowedTotal = max(60, elapsed + 60)
        } else {
            minAllowedTotal = 60
        }
        let newTotal = min(max(totalDurationSeconds + deltaSeconds, minAllowedTotal), 10_800)
        let appliedDelta = newTotal - totalDurationSeconds
        guard appliedDelta != 0 else { return }

        totalDurationSeconds = newTotal
        if state == .running, let startDate = sessionStartDate {
            let elapsed = max(0, Int(clock().timeIntervalSince(startDate)))
            remainingSeconds = max(1, totalDurationSeconds - elapsed)
        } else if state == .running {
            remainingSeconds = max(1, remainingSeconds + appliedDelta)
        } else if state == .paused {
            pausedRemainingSeconds = max(1, pausedRemainingSeconds + appliedDelta)
            remainingSeconds = pausedRemainingSeconds
        }
        LoggingService.logInfo("Extended active session by \(appliedDelta / 60)m (total: \(totalDurationSeconds / 60)m)", category: .timer)
    }

    func trimElapsedSeconds(_ seconds: Int) {
        guard state != .idle, seconds > 0 else { return }
        if isOvertime {
            let now = clock()
            if state == .running, let startDate = sessionStartDate {
                let newStart = min(now, startDate.addingTimeInterval(TimeInterval(seconds)))
                sessionStartDate = newStart
                let elapsed = max(0, Int(now.timeIntervalSince(newStart)))
                let remaining = totalDurationSeconds - elapsed
                if remaining > 0 {
                    isOvertime = false
                    overtimeSeconds = 0
                    remainingSeconds = remaining
                    onTick?(remainingSeconds)
                } else {
                    overtimeSeconds = max(0, -remaining)
                }
            } else {
                let remainingAfterTrim = seconds - overtimeSeconds
                if remainingAfterTrim > 0 {
                    isOvertime = false
                    overtimeSeconds = 0
                    remainingSeconds = min(totalDurationSeconds, remainingAfterTrim)
                    if state == .paused {
                        pausedRemainingSeconds = remainingSeconds
                    }
                    onTick?(remainingSeconds)
                } else {
                    overtimeSeconds = max(0, overtimeSeconds - seconds)
                }
            }
            return
        }
        if state == .running, let startDate = sessionStartDate {
            let now = clock()
            let newStart = min(now, startDate.addingTimeInterval(TimeInterval(seconds)))
            sessionStartDate = newStart
            let elapsed = Int(now.timeIntervalSince(newStart))
            remainingSeconds = max(0, totalDurationSeconds - elapsed)
        } else if state == .paused {
            pausedRemainingSeconds = min(totalDurationSeconds, pausedRemainingSeconds + seconds)
            remainingSeconds = pausedRemainingSeconds
        }
    }

    func completeOvertimeSession() {
        guard isOvertime else { return }
        let baseDuration = totalDurationSeconds
        let overtime = overtimeSeconds
        let completedDuration = baseDuration + overtime
        let completedType = currentSessionType
        let wasAuto = wasAutoStarted
        LoggingService.logInfo("Overtime session completed: \(completedType) (\(completedDuration)s)", category: .timer)
        stopTimer()
        state = .idle
        remainingSeconds = 0
        isOvertime = false
        overtimeSeconds = 0
        sessionStartDate = nil
        totalDurationSeconds = 0
        wasAutoStarted = false
        completedAfterWake = false
        onSessionComplete?(
            SessionCompletionContext(
                sessionType: completedType,
                durationSeconds: completedDuration,
                baseDurationSeconds: baseDuration,
                overtimeSeconds: overtime,
                wasAutoStarted: wasAuto,
                completedAfterWake: false
            )
        )
    }

    func selectSessionType(_ type: SessionType) {
        guard state == .idle else { return }
        currentSessionType = type
    }

    private func durationForCurrentType() -> Int {
        switch currentSessionType {
        case .pomodoro:
            let val = defaults.integer(forKey: UserDefaultsKeys.pomodoroDuration)
            return val > 0 ? val : Constants.defaultPomodoroDuration
        case .shortBreak:
            let val = defaults.integer(forKey: UserDefaultsKeys.shortBreakDuration)
            return val > 0 ? val : Constants.defaultShortBreakDuration
        case .longBreak:
            let val = defaults.integer(forKey: UserDefaultsKeys.longBreakDuration)
            return val > 0 ? val : Constants.defaultLongBreakDuration
        }
    }

    private func startTimer() {
        stopTimer()
        let newTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func tick(afterWake: Bool = false) {
        guard state == .running, let startDate = sessionStartDate else { return }

        let elapsed = Int(clock().timeIntervalSince(startDate))
        let remaining = totalDurationSeconds - elapsed

        if remaining > 0 {
            remainingSeconds = remaining
            onTick?(remainingSeconds)
            return
        }

        if currentSessionType == .pomodoro, defaults.bool(forKey: UserDefaultsKeys.overtimeEnabled) {
            let wasOvertime = isOvertime
            isOvertime = true
            remainingSeconds = 0
            overtimeSeconds = max(0, -remaining)
            if !wasOvertime {
                LoggingService.logInfo("Entering overtime mode", category: .timer)
                onOvertimeStart?(currentSessionType)
            }
            onTick?(0)
            return
        }

        let completedType = currentSessionType
        let completedDuration = totalDurationSeconds
        let wasAuto = wasAutoStarted
        completedAfterWake = afterWake
        LoggingService.logInfo("Session complete: \(completedType) (\(completedDuration)s, afterWake: \(afterWake))", category: .timer)
        stopTimer()
        state = .idle
        remainingSeconds = 0
        isOvertime = false
        overtimeSeconds = 0
        sessionStartDate = nil
        totalDurationSeconds = 0
        wasAutoStarted = false
        onSessionComplete?(
            SessionCompletionContext(
                sessionType: completedType,
                durationSeconds: completedDuration,
                baseDurationSeconds: completedDuration,
                overtimeSeconds: 0,
                wasAutoStarted: wasAuto,
                completedAfterWake: afterWake
            )
        )
    }

    private func setupSleepWakeObservers() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .running else { return }
                self.pausedRemainingSeconds = self.remainingSeconds
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .running else { return }
                self.tick(afterWake: true)
            }
        }
    }

    func advanceToNextSession() {
        LoggingService.logDebug("Advancing from \(currentSessionType), cycle: \(completedPomodorosInCycle)", category: .timer)
        let sessionsUntilLong = defaults.integer(forKey: UserDefaultsKeys.sessionsUntilLongBreak)
        let maxSessions = sessionsUntilLong > 0 ? sessionsUntilLong : Constants.defaultSessionsUntilLongBreak

        switch currentSessionType {
        case .pomodoro:
            completedPomodorosInCycle += 1
            if completedPomodorosInCycle >= maxSessions {
                currentSessionType = .longBreak
            } else {
                currentSessionType = .shortBreak
            }
        case .shortBreak, .longBreak:
            if currentSessionType == .longBreak {
                completedPomodorosInCycle = 0
            }
            currentSessionType = .pomodoro
        }
    }
}
