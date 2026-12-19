import Foundation
import SwiftUI
import SwiftData

@Observable
final class TimerViewModel {
    var timerService: TimerService
    var notificationService: NotificationService
    var gamificationViewModel: GamificationViewModel
    var remindersViewModel: RemindersViewModel
    let soundService: SoundService
    let hotkeyService: GlobalHotkeyService
    let calendarService: CalendarService
    let idleMonitorService: IdleMonitorService
    let distractionGuardService: DistractionGuardService
    let autoStartGuardService: AutoStartGuardChecking
    let shortcutAutomationService: ShortcutAutomationService
    let mediaControlService: MediaControlService
    let widgetSnapshotService: WidgetSnapshotService
    let floatingPanelController: FloatingTimerPanelController
    let breakOverlayController: BreakOverlayController
    private let defaults: UserDefaults

    private var defaultsRevision: Int = 0
    @ObservationIgnored nonisolated(unsafe) private var defaultsObserver: NSObjectProtocol?

    var timerState: TimerState { timerService.state }
    var remainingSeconds: Int { timerService.remainingSeconds }
    var currentSessionType: SessionType { timerService.currentSessionType }
    var completedPomodorosInCycle: Int { timerService.completedPomodorosInCycle }
    var isOvertime: Bool { timerService.isOvertime }
    var overtimeSeconds: Int { timerService.overtimeSeconds }

    var quickTaskTitle: String {
        didSet { defaults.set(quickTaskTitle, forKey: UserDefaultsKeys.quickTaskTitle) }
    }

    var quickTaskTag: String {
        didSet { defaults.set(quickTaskTag, forKey: UserDefaultsKeys.quickTaskTag) }
    }

    var selectedProjectId: UUID? {
        didSet {
            if let id = selectedProjectId {
                defaults.set(id.uuidString, forKey: UserDefaultsKeys.selectedProjectId)
            } else {
                defaults.removeObject(forKey: UserDefaultsKeys.selectedProjectId)
            }
            loadSelectedProjectName()
        }
    }

    var selectedProjectName: String? = nil
    var upcomingMeeting: UpcomingMeeting? = nil

    var ambientSoundMode: AmbientSoundMode {
        didSet {
            defaults.set(ambientSoundMode.rawValue, forKey: UserDefaultsKeys.ambientSoundMode)
            syncAmbientAudio()
        }
    }

    var isFloatingTimerVisible: Bool = false
    var floatingWidgetSize: FloatingWidgetSize {
        didSet { floatingPanelController.setSize(floatingWidgetSize) }
    }
    var pendingIdleTrimSeconds: Int?
    var completedReminderPrompt: ReminderItem?

    var isBreakOverlayEnabled: Bool {
        _ = defaultsRevision
        if let stored = defaults.object(forKey: UserDefaultsKeys.breakOverlayEnabled) as? Bool {
            return stored
        }
        return true
    }

    var formattedTime: String {
        if isOvertime {
            let minutes = overtimeSeconds / 60
            let seconds = overtimeSeconds % 60
            return String(format: "+%02d:%02d", minutes, seconds)
        }
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var configuredDurationSeconds: Int {
        _ = defaultsRevision
        let durationKey: String
        switch currentSessionType {
        case .pomodoro: durationKey = UserDefaultsKeys.pomodoroDuration
        case .shortBreak: durationKey = UserDefaultsKeys.shortBreakDuration
        case .longBreak: durationKey = UserDefaultsKeys.longBreakDuration
        }
        let minutes = defaults.integer(forKey: durationKey)
        return (minutes > 0 ? minutes : currentSessionType.defaultDurationMinutes) * 60
    }

    var configuredDurationFormatted: String {
        let total = configuredDurationSeconds
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var sessionProgress: Double {
        guard timerState != .idle else { return 0 }
        if isOvertime { return 1 }
        let total = max(timerService.totalDurationSeconds, configuredDurationSeconds)
        guard total > 0 else { return 0 }
        let ratio = 1.0 - (Double(remainingSeconds) / Double(total))
        return min(max(ratio, 0), 1)
    }

    var menuBarSystemImage: String {
        switch timerState {
        case .idle:
            return "timer"
        case .paused:
            return "pause.circle"
        case .running:
            switch currentSessionType {
            case .pomodoro: return "timer"
            case .shortBreak: return "cup.and.saucer.fill"
            case .longBreak: return "leaf.fill"
            }
        }
    }

    private static let endTimeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt
    }()

    var menuBarTitle: String {
        guard timerState != .idle else { return "" }
        _ = defaultsRevision
        if defaults.bool(forKey: UserDefaultsKeys.showEndTimeInMenuBar),
           let endDate = timerService.estimatedEndDate {
            return "\(formattedTime) · \(Self.endTimeFormatter.string(from: endDate))"
        }
        return formattedTime
    }

    var modelContext: ModelContext?
    var currentError: AppError?
    var displayError: AppError? { currentError ?? remindersViewModel.currentError }
    private var dailyPomodoroCount: Int = 0
    private var dailyPomodoroDay: Date = Calendar.current.startOfDay(for: Date())

    init(
        timerService: TimerService = TimerService(),
        notificationService: NotificationService = NotificationService(),
        gamificationViewModel: GamificationViewModel = GamificationViewModel(),
        remindersViewModel: RemindersViewModel = RemindersViewModel(),
        soundService: SoundService = SoundService(),
        hotkeyService: GlobalHotkeyService = GlobalHotkeyService(),
        calendarService: CalendarService = CalendarService(),
        idleMonitorService: IdleMonitorService = IdleMonitorService(),
        distractionGuardService: DistractionGuardService = DistractionGuardService(),
        autoStartGuardService: AutoStartGuardChecking? = nil,
        breakOverlayController: BreakOverlayController? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.timerService = timerService
        self.notificationService = notificationService
        self.gamificationViewModel = gamificationViewModel
        self.remindersViewModel = remindersViewModel
        self.soundService = soundService
        self.hotkeyService = hotkeyService
        self.calendarService = calendarService
        self.idleMonitorService = idleMonitorService
        self.distractionGuardService = distractionGuardService
        self.defaults = defaults
        self.autoStartGuardService = autoStartGuardService ?? AutoStartGuardService()
        self.shortcutAutomationService = ShortcutAutomationService(defaults: defaults)
        self.mediaControlService = MediaControlService()
        self.widgetSnapshotService = WidgetSnapshotService(defaults: defaults)
        self.floatingPanelController = FloatingTimerPanelController(defaults: defaults)
        self.breakOverlayController = breakOverlayController ?? BreakOverlayController(defaults: defaults)
        self.quickTaskTitle = defaults.string(forKey: UserDefaultsKeys.quickTaskTitle) ?? ""
        self.quickTaskTag = defaults.string(forKey: UserDefaultsKeys.quickTaskTag) ?? ""
        if let rawProj = defaults.string(forKey: UserDefaultsKeys.selectedProjectId) {
            self.selectedProjectId = UUID(uuidString: rawProj)
        }
        let rawAmbient = defaults.string(forKey: UserDefaultsKeys.ambientSoundMode) ?? AmbientSoundMode.off.rawValue
        self.ambientSoundMode = AmbientSoundMode(rawValue: rawAmbient) ?? .off
        self.floatingWidgetSize = floatingPanelController.size
        setupCallbacks()

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: defaults,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.defaultsRevision &+= 1
                if (self.timerState == .running && self.currentSessionType == .pomodoro)
                    || self.soundService.isAmbientRunning
                    || self.distractionGuardService.isMonitoring {
                    self.syncActiveMonitors()
                }
            }
        }
    }

    deinit {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    func clearError() {
        currentError = nil
        remindersViewModel.currentError = nil
    }

    func shouldAutoStart(for nextType: SessionType) -> Bool {
        let key = nextType == .pomodoro ? UserDefaultsKeys.autoStartFocus : UserDefaultsKeys.autoStartBreaks
        if let stored = defaults.object(forKey: key) as? Bool {
            return stored
        }
        if defaults.bool(forKey: UserDefaultsKeys.autoStartNextSession) {
            return true
        }
        return true
    }

    func startFocus(duration: Int? = nil, suppressBreakOverlay: Bool = false, autoStarted: Bool = false) {
        pendingIdleTrimSeconds = nil
        if !autoStarted {
            breakOverlayController.cancelTransitionPill()
        }
        let wasIdle = timerState == .idle
        let sessionType = currentSessionType

        timerService.start(duration: duration, autoStarted: autoStarted)
        syncActiveMonitors()
        publishWidgetSnapshot()

        if wasIdle && timerState == .running {
            if sessionType == .pomodoro {
                shortcutAutomationService.triggerFocusStarted()
            } else {
                shortcutAutomationService.triggerBreakStarted()
                if defaults.bool(forKey: UserDefaultsKeys.mediaAutoPauseEnabled) {
                    mediaControlService.pauseMediaPlayersIfRunning()
                }
            }
        }

        if wasIdle && sessionType != .pomodoro && !suppressBreakOverlay && isBreakOverlayEnabled && timerState == .running {
            breakOverlayController.presentFullScreenOverlay(viewModel: self, autoStarted: autoStarted)
        }
    }

    func stopCycle() {
        pendingIdleTrimSeconds = nil
        breakOverlayController.cancelPending()
        timerService.stopToFocus()
        syncActiveMonitors()
    }

    func pause() {
        timerService.pause()
        syncActiveMonitors()
    }

    func togglePauseResume() {
        if timerState == .running {
            pause()
        } else if timerState == .paused {
            startFocus(suppressBreakOverlay: true)
        } else {
            startFocus()
        }
    }

    func reset() {
        pendingIdleTrimSeconds = nil
        timerService.reset()
        breakOverlayController.cancelPending()
        syncActiveMonitors()
    }

    func skip() {
        pendingIdleTrimSeconds = nil
        timerService.skip()
        breakOverlayController.cancelPending()
        syncActiveMonitors()
    }

    func selectSessionType(_ type: SessionType) {
        breakOverlayController.cancelPending()
        timerService.selectSessionType(type)
    }

    func previewBreakOverlay() {
        breakOverlayController.presentPreviewOverlay(viewModel: self)
    }

    func extendActiveSession(by deltaMinutes: Int) {
        timerService.extendActiveSession(by: deltaMinutes)
    }

    func completeOvertimeSession() {
        timerService.completeOvertimeSession()
    }

    func adjustConfiguredDuration(by deltaMinutes: Int) {
        guard timerState == .idle else { return }
        let durationKey: String
        let maxMinutes: Int
        switch currentSessionType {
        case .pomodoro:
            durationKey = UserDefaultsKeys.pomodoroDuration
            maxMinutes = 120
        case .shortBreak:
            durationKey = UserDefaultsKeys.shortBreakDuration
            maxMinutes = 60
        case .longBreak:
            durationKey = UserDefaultsKeys.longBreakDuration
            maxMinutes = 120
        }
        let stored = defaults.integer(forKey: durationKey)
        let current = stored > 0 ? stored : currentSessionType.defaultDurationMinutes
        let clamped = min(max(current + deltaMinutes, 1), maxMinutes)
        defaults.set(clamped, forKey: durationKey)
    }

    func toggleFloatingTimer() {
        floatingPanelController.toggle(viewModel: self)
        isFloatingTimerVisible = floatingPanelController.isVisible
    }

    func cycleFloatingWidgetSize() {
        floatingPanelController.cycleSize()
        floatingWidgetSize = floatingPanelController.size
    }

    func cycleAmbientSound() {
        let all = AmbientSoundMode.allCases
        if let idx = all.firstIndex(of: ambientSoundMode) {
            ambientSoundMode = all[(idx + 1) % all.count]
        }
    }

    func trimIdleTime() {
        if let seconds = pendingIdleTrimSeconds {
            timerService.trimElapsedSeconds(seconds)
        }
        pendingIdleTrimSeconds = nil
    }

    func dismissIdlePrompt() {
        pendingIdleTrimSeconds = nil
    }

    func completeLinkedReminder() {
        Task {
            await remindersViewModel.completeSelectedReminder()
            await MainActor.run {
                completedReminderPrompt = nil
            }
        }
    }

    func dismissReminderPrompt() {
        completedReminderPrompt = nil
    }

    func refreshHotkeysFromDefaults() {
        let enabled = defaults.bool(forKey: UserDefaultsKeys.globalHotkeysEnabled)
        hotkeyService.setEnabled(enabled)
    }

    func reloadFromPersistence() {
        quickTaskTitle = defaults.string(forKey: UserDefaultsKeys.quickTaskTitle) ?? ""
        quickTaskTag = defaults.string(forKey: UserDefaultsKeys.quickTaskTag) ?? ""
        if let rawProj = defaults.string(forKey: UserDefaultsKeys.selectedProjectId) {
            selectedProjectId = UUID(uuidString: rawProj)
        } else {
            selectedProjectId = nil
        }
        loadSelectedProjectName()
        loadDailyPomodoroCount()
        gamificationViewModel.reloadFromDefaults()
        publishWidgetSnapshot()
    }

    func onLaunch(registerHotkeys: Bool = true) {
        gamificationViewModel.checkStreakOnLaunch()
        loadDailyPomodoroCount()
        loadSelectedProjectName()
        if registerHotkeys {
            refreshHotkeysFromDefaults()
        }
        refreshUpcomingMeeting()
        publishWidgetSnapshot()
    }

    func refreshUpcomingMeeting() {
        guard defaults.bool(forKey: UserDefaultsKeys.calendarMeetingGuardEnabled) else {
            upcomingMeeting = nil
            return
        }
        upcomingMeeting = calendarService.fetchNextUpcomingMeeting(withinMinutes: 90)
    }

    func publishWidgetSnapshot() {
        let stateStr: String = switch timerState {
        case .idle: "idle"
        case .running: "running"
        case .paused: "paused"
        }
        let storedGoal = defaults.integer(forKey: UserDefaultsKeys.dailyGoal)
        let goal = storedGoal > 0 ? storedGoal : Constants.defaultDailyGoal
        widgetSnapshotService.publish(
            WidgetTimerSnapshot(
                state: stateStr,
                sessionType: currentSessionType.displayName,
                formattedTime: timerState == .idle ? configuredDurationFormatted : formattedTime,
                progress: sessionProgress,
                dailyCompleted: dailyPomodoroCount,
                dailyGoal: goal,
                currentStreak: gamificationViewModel.currentStreak,
                activeTask: resolvedSessionTitle,
                activeProject: selectedProjectName,
                updatedAt: Date()
            )
        )
    }

    private func setupCallbacks() {
        hotkeyService.onStartPause = { [weak self] in
            guard let self else { return }
            if self.isOvertime {
                self.completeOvertimeSession()
            } else {
                self.togglePauseResume()
            }
        }
        hotkeyService.onReset = { [weak self] in
            self?.reset()
        }
        hotkeyService.onSkip = { [weak self] in
            self?.skip()
        }

        idleMonitorService.onReturnFromIdle = { [weak self] awaySeconds in
            guard let self, self.timerState == .running, self.currentSessionType == .pomodoro else { return }
            self.pendingIdleTrimSeconds = awaySeconds
        }

        distractionGuardService.onDistractingAppActivated = { [weak self] appName in
            guard let self, self.timerState == .running, self.currentSessionType == .pomodoro else { return }
            let task = self.resolvedSessionTitle
            self.notificationService.sendFocusGuardNudge(appName: appName, taskTitle: task)
        }

        timerService.onTick = { [weak self] remaining in
            guard let self else { return }
            let boundary = self.isOvertime
                ? (self.overtimeSeconds > 0 && self.overtimeSeconds % 60 == 0)
                : (remaining % 60 == 0)
            if boundary {
                self.publishWidgetSnapshot()
                self.refreshUpcomingMeeting()
            }
        }

        timerService.onOvertimeStart = { [weak self] sessionType in
            guard let self else { return }
            self.playCompletionChime(for: sessionType)
        }

        timerService.onSessionComplete = { [weak self] context in
            self?.handleSessionComplete(context)
        }
    }

    private func handleSessionComplete(_ context: SessionCompletionContext) {
        let sessionType = context.sessionType
        let duration = context.durationSeconds

        if sessionType == .pomodoro,
           autoStartGuardService.isGhostAutoStartedFocus(
               wasAutoStarted: context.wasAutoStarted,
               durationSeconds: duration
           ) {
            LoggingService.logInfo("Discarding ghost auto-started focus session (\(duration)s with zero input)", category: .timer)
            breakOverlayController.cancelPending()
            timerService.stopToFocus()
            notificationService.sendAutoFlowPausedWhileAway(reason: "No activity detected during auto-started focus.")
            syncActiveMonitors()
            return
        }

        let linkedReminder = remindersViewModel.selectedReminder
        let endDate = Date()
        let startDate = endDate.addingTimeInterval(-Double(duration))

        refreshDailyPomodoroCountIfNeeded()
        if sessionType == .pomodoro {
            dailyPomodoroCount += 1
            if let linkedReminder {
                let minutes = max(1, duration / 60)
                Task { await self.remindersViewModel.logFocusTime(minutes: minutes) }
                completedReminderPrompt = linkedReminder
            }

            if defaults.bool(forKey: UserDefaultsKeys.calendarSyncEnabled) {
                let calendarName = defaults.string(forKey: UserDefaultsKeys.calendarName) ?? Constants.defaultCalendarName
                let eventTitle = "FocusBar: \(resolvedSessionTitle ?? "Focus Session")"
                let notes = quickTaskTag.isEmpty ? nil : "#\(quickTaskTag)"
                Task {
                    await self.calendarService.logCompletedSession(
                        title: eventTitle,
                        startDate: startDate,
                        endDate: endDate,
                        notes: notes,
                        calendarName: calendarName
                    )
                }
            }
        }

        let recordedSession = recordSession(
            type: sessionType,
            duration: duration,
            overtimeSeconds: context.overtimeSeconds,
            completed: true
        )

        if let ctx = modelContext {
            let earnedXP = gamificationViewModel.processSessionComplete(
                sessionType: sessionType,
                durationSeconds: duration,
                dailyPomodoros: dailyPomodoroCount,
                modelContext: ctx,
                notificationService: notificationService
            )
            if let recordedSession, recordedSession.xpEarned != earnedXP {
                recordedSession.xpEarned = earnedXP
                do {
                    try ctx.save()
                } catch {
                    LoggingService.logError(
                        .dataError("Failed to persist earned XP: \(error.localizedDescription)"),
                        context: "TimerViewModel.handleSessionComplete"
                    )
                }
            }
        }

        playCompletionChime(for: sessionType)
        shortcutAutomationService.triggerSessionCompleted()
        if sessionType == .pomodoro && defaults.bool(forKey: UserDefaultsKeys.mediaAutoPauseEnabled) {
            mediaControlService.pauseMediaPlayersIfRunning()
        }
        publishWidgetSnapshot()

        timerService.advanceToNextSession()
        let nextType = timerService.currentSessionType

        notificationService.sendSessionComplete(
            sessionType: sessionType,
            nextSessionType: nextType,
            includeSystemSound: false
        )

        scheduleNextAutoFlowIfEnabled(
            completedType: sessionType,
            completedDuration: duration,
            completedAfterWake: context.completedAfterWake,
            nextType: nextType
        )
        syncActiveMonitors()
    }

    private func scheduleNextAutoFlowIfEnabled(
        completedType: SessionType,
        completedDuration: Int,
        completedAfterWake: Bool,
        nextType: SessionType
    ) {
        let shouldAutoStart = shouldAutoStart(for: nextType)
        if !shouldAutoStart {
            if breakOverlayController.isOverlayActive {
                breakOverlayController.showBreakComplete(viewModel: self, autoStartNext: false)
            }
            return
        }

        let previousBreakSeconds = completedType == .pomodoro ? 0 : completedDuration
        guard autoStartGuardService.canAutoStart(
            nextType: nextType,
            completedAfterWake: completedAfterWake,
            previousBreakSeconds: previousBreakSeconds
        ) else {
            LoggingService.logInfo("Auto-start paused by AFK guard for \(nextType)", category: .timer)
            if breakOverlayController.isOverlayActive {
                breakOverlayController.dismiss()
            }
            notificationService.sendAutoFlowPausedWhileAway()
            return
        }

        if nextType != .pomodoro {
            if isBreakOverlayEnabled, breakOverlayController.triggerBreakAfterFocus(viewModel: self) {
                return
            }
            breakOverlayController.triggerTransitionCountdown(
                for: nextType,
                viewModel: self,
                presentOverlayOnComplete: false
            )
        } else if breakOverlayController.isOverlayActive {
            breakOverlayController.showBreakComplete(viewModel: self, autoStartNext: true)
        } else {
            breakOverlayController.triggerTransitionCountdown(
                for: .pomodoro,
                viewModel: self,
                presentOverlayOnComplete: false
            )
        }
    }

    private var resolvedSessionTitle: String? {
        let trimmed = quickTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return remindersViewModel.selectedReminder?.title
    }

    private func playCompletionChime(for sessionType: SessionType) {
        guard defaults.bool(forKey: UserDefaultsKeys.soundEnabled) else { return }
        let key = sessionType == .pomodoro ? UserDefaultsKeys.focusEndSound : UserDefaultsKeys.breakEndSound
        let customKey = sessionType == .pomodoro ? UserDefaultsKeys.customFocusChimePath : UserDefaultsKeys.customBreakChimePath
        let rawSound = defaults.string(forKey: key) ?? ChimeSound.glass.rawValue
        let sound = ChimeSound(rawValue: rawSound) ?? .glass
        let storedVol = defaults.object(forKey: UserDefaultsKeys.soundVolume) as? Double ?? 0.75
        let customPath = defaults.string(forKey: customKey)
        soundService.playChime(sound, volume: Float(storedVol), customFilePath: customPath)
    }

    func syncActiveMonitors() {
        syncAmbientAudio()

        let isRunningFocus = timerState == .running && currentSessionType == .pomodoro
        if isRunningFocus && defaults.bool(forKey: UserDefaultsKeys.idleDetectionEnabled) {
            let threshold = defaults.integer(forKey: UserDefaultsKeys.idleThresholdMinutes)
            idleMonitorService.startMonitoring(thresholdMinutes: threshold > 0 ? threshold : Constants.defaultIdleThresholdMinutes)
        } else {
            idleMonitorService.stopMonitoring()
        }

        if isRunningFocus && defaults.bool(forKey: UserDefaultsKeys.distractionGuardEnabled) {
            let rawIDs = defaults.string(forKey: UserDefaultsKeys.blockedBundleIDs) ?? ""
            let ids = rawIDs.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let rawMode = defaults.string(forKey: UserDefaultsKeys.distractionGuardMode) ?? DistractionGuardMode.shield.rawValue
            let mode = DistractionGuardMode(rawValue: rawMode) ?? .shield
            distractionGuardService.startMonitoring(
                blockedBundleIDs: ids,
                mode: mode,
                taskTitle: resolvedSessionTitle
            )
        } else {
            distractionGuardService.stopMonitoring()
        }
    }

    private func syncAmbientAudio() {
        let isRunningFocus = timerState == .running && currentSessionType == .pomodoro
        if isRunningFocus && ambientSoundMode != .off {
            let vol = defaults.object(forKey: UserDefaultsKeys.ambientVolume) as? Double ?? 0.35
            let mix = SoundscapeMix.load(from: defaults)
            soundService.startAmbient(mode: ambientSoundMode, volume: Float(vol), mix: mix)
        } else {
            soundService.stopAmbient()
        }
    }

    @discardableResult
    private func recordSession(type: SessionType, duration: Int, overtimeSeconds: Int = 0, completed: Bool) -> Session? {
        guard let modelContext else { return nil }
        let xp = completed ? gamificationViewModel.gamificationService.calculateXP(
            sessionType: type,
            streakDays: gamificationViewModel.streakService.currentStreak,
            level: gamificationViewModel.currentLevel,
            dailyGoalJustMet: false
        ).totalXP : 0

        let trimmedTask = quickTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTag = quickTaskTag.trimmingCharacters(in: .whitespacesAndNewlines)
        let overtime = max(0, overtimeSeconds)

        let session = Session(
            startTime: Date().addingTimeInterval(-Double(duration)),
            duration: duration,
            type: type,
            completed: completed,
            reminderId: remindersViewModel.selectedReminder?.id,
            reminderTitle: remindersViewModel.selectedReminder?.title,
            xpEarned: xp,
            taskTitle: trimmedTask.isEmpty ? nil : trimmedTask,
            tag: trimmedTag.isEmpty ? nil : trimmedTag,
            notes: nil,
            overtimeSeconds: overtime,
            projectId: selectedProjectId,
            projectName: selectedProjectName
        )
        session.endTime = Date()
        modelContext.insert(session)
        do {
            try modelContext.save()
        } catch {
            let appError = AppError.dataError("Failed to save session: \(error.localizedDescription)")
            LoggingService.logError(appError, context: "recordSession")
            currentError = appError
        }
        return session
    }

    private func refreshDailyPomodoroCountIfNeeded() {
        let today = Calendar.current.startOfDay(for: Date())
        if !Calendar.current.isDate(today, inSameDayAs: dailyPomodoroDay) {
            dailyPomodoroDay = today
            loadDailyPomodoroCount()
        }
    }

    private func loadSelectedProjectName() {
        guard let modelContext, let pid = selectedProjectId else {
            selectedProjectName = nil
            return
        }
        let descriptor = FetchDescriptor<Project>(
            predicate: #Predicate { $0.id == pid }
        )
        if let match = try? modelContext.fetch(descriptor).first {
            selectedProjectName = match.name
        } else {
            selectedProjectId = nil
            selectedProjectName = nil
        }
    }

    private func loadDailyPomodoroCount() {
        let today = Calendar.current.startOfDay(for: Date())
        dailyPomodoroDay = today
        guard let modelContext else {
            dailyPomodoroCount = 0
            return
        }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        let pomodoroType = SessionType.pomodoro.rawValue

        let descriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.startTime >= today && $0.startTime < tomorrow && $0.completed == true && $0.type == pomodoroType }
        )
        do {
            dailyPomodoroCount = try modelContext.fetch(descriptor).count
        } catch {
            LoggingService.logError(.dataError("Failed to load daily pomodoro count: \(error.localizedDescription)"), context: "loadDailyPomodoroCount")
            dailyPomodoroCount = 0
        }
    }
}
