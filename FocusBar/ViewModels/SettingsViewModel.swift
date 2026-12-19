import Foundation
import SwiftUI
import ServiceManagement

@Observable
final class SettingsViewModel {
    private let defaults: UserDefaults

    var pomodoroDuration: Int {
        didSet { defaults.set(pomodoroDuration, forKey: UserDefaultsKeys.pomodoroDuration) }
    }
    var shortBreakDuration: Int {
        didSet { defaults.set(shortBreakDuration, forKey: UserDefaultsKeys.shortBreakDuration) }
    }
    var longBreakDuration: Int {
        didSet { defaults.set(longBreakDuration, forKey: UserDefaultsKeys.longBreakDuration) }
    }
    var sessionsUntilLongBreak: Int {
        didSet { defaults.set(sessionsUntilLongBreak, forKey: UserDefaultsKeys.sessionsUntilLongBreak) }
    }
    var autoStartBreaks: Bool {
        didSet { defaults.set(autoStartBreaks, forKey: UserDefaultsKeys.autoStartBreaks) }
    }
    var autoStartFocus: Bool {
        didSet { defaults.set(autoStartFocus, forKey: UserDefaultsKeys.autoStartFocus) }
    }
    var overtimeEnabled: Bool {
        didSet { defaults.set(overtimeEnabled, forKey: UserDefaultsKeys.overtimeEnabled) }
    }
    var breakOverlayEnabled: Bool {
        didSet { defaults.set(breakOverlayEnabled, forKey: UserDefaultsKeys.breakOverlayEnabled) }
    }
    var breakOverlayStrictness: String {
        didSet { defaults.set(breakOverlayStrictness, forKey: UserDefaultsKeys.breakOverlayStrictness) }
    }
    var breakOverlayWarningSeconds: Int {
        didSet { defaults.set(breakOverlayWarningSeconds, forKey: UserDefaultsKeys.breakOverlayWarningSeconds) }
    }
    var breakOverlaySuppressInCalls: Bool {
        didSet { defaults.set(breakOverlaySuppressInCalls, forKey: UserDefaultsKeys.breakOverlaySuppressInCalls) }
    }

    var menuBarDisplayMode: String {
        didSet { defaults.set(menuBarDisplayMode, forKey: UserDefaultsKeys.menuBarDisplayMode) }
    }
    var showEndTimeInMenuBar: Bool {
        didSet { defaults.set(showEndTimeInMenuBar, forKey: UserDefaultsKeys.showEndTimeInMenuBar) }
    }
    var floatingWidgetSize: String {
        didSet { defaults.set(floatingWidgetSize, forKey: UserDefaultsKeys.floatingWidgetSize) }
    }
    var openMainWindowOnLaunch: Bool {
        didSet { defaults.set(openMainWindowOnLaunch, forKey: UserDefaultsKeys.openMainWindowOnLaunch) }
    }

    var soundEnabled: Bool {
        didSet { defaults.set(soundEnabled, forKey: UserDefaultsKeys.soundEnabled) }
    }
    var bannerEnabled: Bool {
        didSet { defaults.set(bannerEnabled, forKey: UserDefaultsKeys.bannerEnabled) }
    }
    var focusEndSound: String {
        didSet { defaults.set(focusEndSound, forKey: UserDefaultsKeys.focusEndSound) }
    }
    var breakEndSound: String {
        didSet { defaults.set(breakEndSound, forKey: UserDefaultsKeys.breakEndSound) }
    }
    var soundVolume: Double {
        didSet { defaults.set(soundVolume, forKey: UserDefaultsKeys.soundVolume) }
    }
    var ambientSoundMode: String {
        didSet { defaults.set(ambientSoundMode, forKey: UserDefaultsKeys.ambientSoundMode) }
    }
    var ambientVolume: Double {
        didSet { defaults.set(ambientVolume, forKey: UserDefaultsKeys.ambientVolume) }
    }

    var globalHotkeysEnabled: Bool {
        didSet { defaults.set(globalHotkeysEnabled, forKey: UserDefaultsKeys.globalHotkeysEnabled) }
    }
    var calendarSyncEnabled: Bool {
        didSet { defaults.set(calendarSyncEnabled, forKey: UserDefaultsKeys.calendarSyncEnabled) }
    }
    var calendarName: String {
        didSet { defaults.set(calendarName, forKey: UserDefaultsKeys.calendarName) }
    }
    var idleDetectionEnabled: Bool {
        didSet { defaults.set(idleDetectionEnabled, forKey: UserDefaultsKeys.idleDetectionEnabled) }
    }
    var idleThresholdMinutes: Int {
        didSet { defaults.set(idleThresholdMinutes, forKey: UserDefaultsKeys.idleThresholdMinutes) }
    }
    var distractionGuardEnabled: Bool {
        didSet { defaults.set(distractionGuardEnabled, forKey: UserDefaultsKeys.distractionGuardEnabled) }
    }
    var distractionGuardMode: String {
        didSet { defaults.set(distractionGuardMode, forKey: UserDefaultsKeys.distractionGuardMode) }
    }
    var blockedBundleIDs: String {
        didSet { defaults.set(blockedBundleIDs, forKey: UserDefaultsKeys.blockedBundleIDs) }
    }

    var dailyGoal: Int {
        didSet { defaults.set(dailyGoal, forKey: UserDefaultsKeys.dailyGoal) }
    }

    // v3.0 Pro Settings
    var soundscapeMix: SoundscapeMix {
        didSet { soundscapeMix.save(to: defaults) }
    }
    var customFocusChimePath: String {
        didSet { defaults.set(customFocusChimePath, forKey: UserDefaultsKeys.customFocusChimePath) }
    }
    var customBreakChimePath: String {
        didSet { defaults.set(customBreakChimePath, forKey: UserDefaultsKeys.customBreakChimePath) }
    }
    var hotkeyStartPause: HotkeyBinding {
        didSet { hotkeyStartPause.save(forKey: UserDefaultsKeys.hotkeyStartPause, to: defaults) }
    }
    var hotkeyReset: HotkeyBinding {
        didSet { hotkeyReset.save(forKey: UserDefaultsKeys.hotkeyReset, to: defaults) }
    }
    var hotkeySkip: HotkeyBinding {
        didSet { hotkeySkip.save(forKey: UserDefaultsKeys.hotkeySkip, to: defaults) }
    }
    var shortcutOnFocusStart: String {
        didSet { defaults.set(shortcutOnFocusStart, forKey: UserDefaultsKeys.shortcutOnFocusStart) }
    }
    var shortcutOnBreakStart: String {
        didSet { defaults.set(shortcutOnBreakStart, forKey: UserDefaultsKeys.shortcutOnBreakStart) }
    }
    var shortcutOnSessionComplete: String {
        didSet { defaults.set(shortcutOnSessionComplete, forKey: UserDefaultsKeys.shortcutOnSessionComplete) }
    }
    var mediaAutoPauseEnabled: Bool {
        didSet { defaults.set(mediaAutoPauseEnabled, forKey: UserDefaultsKeys.mediaAutoPauseEnabled) }
    }
    var calendarMeetingGuardEnabled: Bool {
        didSet { defaults.set(calendarMeetingGuardEnabled, forKey: UserDefaultsKeys.calendarMeetingGuardEnabled) }
    }
    var breakBreathingGuideEnabled: Bool {
        didSet { defaults.set(breakBreathingGuideEnabled, forKey: UserDefaultsKeys.breakBreathingGuideEnabled) }
    }

    var customPresets: [TimerPreset]
    var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    var launchAtLoginError: String?

#if !MAC_APP_STORE
    var isCheckingUpdates = false
    var updateStatus: UpdateCheckResult?

    private let updateService = UpdateCheckService()
#endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.pomodoroDuration = Self.intValue(defaults, key: UserDefaultsKeys.pomodoroDuration, default: Constants.defaultPomodoroDuration)
        self.shortBreakDuration = Self.intValue(defaults, key: UserDefaultsKeys.shortBreakDuration, default: Constants.defaultShortBreakDuration)
        self.longBreakDuration = Self.intValue(defaults, key: UserDefaultsKeys.longBreakDuration, default: Constants.defaultLongBreakDuration)
        self.sessionsUntilLongBreak = Self.intValue(defaults, key: UserDefaultsKeys.sessionsUntilLongBreak, default: Constants.defaultSessionsUntilLongBreak)
        self.autoStartBreaks = Self.boolValue(defaults, key: UserDefaultsKeys.autoStartBreaks, default: true)
        self.autoStartFocus = Self.boolValue(defaults, key: UserDefaultsKeys.autoStartFocus, default: true)
        self.overtimeEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.overtimeEnabled, default: false)
        self.breakOverlayEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.breakOverlayEnabled, default: true)
        self.breakOverlayStrictness = defaults.string(forKey: UserDefaultsKeys.breakOverlayStrictness) ?? BreakOverlayStrictness.friction.rawValue
        self.breakOverlayWarningSeconds = Self.intOrZeroValue(defaults, key: UserDefaultsKeys.breakOverlayWarningSeconds, default: 10)
        self.breakOverlaySuppressInCalls = Self.boolValue(defaults, key: UserDefaultsKeys.breakOverlaySuppressInCalls, default: true)

        self.menuBarDisplayMode = defaults.string(forKey: UserDefaultsKeys.menuBarDisplayMode) ?? MenuBarDisplayMode.timerText.rawValue
        self.showEndTimeInMenuBar = Self.boolValue(defaults, key: UserDefaultsKeys.showEndTimeInMenuBar, default: false)
        self.floatingWidgetSize = defaults.string(forKey: UserDefaultsKeys.floatingWidgetSize) ?? FloatingWidgetSize.compact.rawValue
        self.openMainWindowOnLaunch = Self.boolValue(defaults, key: UserDefaultsKeys.openMainWindowOnLaunch, default: true)

        self.soundEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.soundEnabled, default: true)
        self.bannerEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.bannerEnabled, default: true)
        self.focusEndSound = defaults.string(forKey: UserDefaultsKeys.focusEndSound) ?? ChimeSound.glass.rawValue
        self.breakEndSound = defaults.string(forKey: UserDefaultsKeys.breakEndSound) ?? ChimeSound.ping.rawValue
        self.soundVolume = Self.doubleValue(defaults, key: UserDefaultsKeys.soundVolume, default: 0.75)
        self.ambientSoundMode = defaults.string(forKey: UserDefaultsKeys.ambientSoundMode) ?? AmbientSoundMode.off.rawValue
        self.ambientVolume = Self.doubleValue(defaults, key: UserDefaultsKeys.ambientVolume, default: 0.35)

        self.globalHotkeysEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.globalHotkeysEnabled, default: true)
        self.calendarSyncEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.calendarSyncEnabled, default: false)
        self.calendarName = defaults.string(forKey: UserDefaultsKeys.calendarName) ?? Constants.defaultCalendarName
        self.idleDetectionEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.idleDetectionEnabled, default: false)
        self.idleThresholdMinutes = Self.intValue(defaults, key: UserDefaultsKeys.idleThresholdMinutes, default: Constants.defaultIdleThresholdMinutes)
        self.distractionGuardEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.distractionGuardEnabled, default: false)
        self.distractionGuardMode = defaults.string(forKey: UserDefaultsKeys.distractionGuardMode) ?? DistractionGuardMode.shield.rawValue
        self.blockedBundleIDs = defaults.string(forKey: UserDefaultsKeys.blockedBundleIDs) ?? ""
        self.dailyGoal = Self.intValue(defaults, key: UserDefaultsKeys.dailyGoal, default: Constants.defaultDailyGoal)
        self.soundscapeMix = SoundscapeMix.load(from: defaults)
        self.customFocusChimePath = defaults.string(forKey: UserDefaultsKeys.customFocusChimePath) ?? ""
        self.customBreakChimePath = defaults.string(forKey: UserDefaultsKeys.customBreakChimePath) ?? ""
        self.hotkeyStartPause = HotkeyBinding.load(forKey: UserDefaultsKeys.hotkeyStartPause, default: .defaultStartPause, from: defaults)
        self.hotkeyReset = HotkeyBinding.load(forKey: UserDefaultsKeys.hotkeyReset, default: .defaultReset, from: defaults)
        self.hotkeySkip = HotkeyBinding.load(forKey: UserDefaultsKeys.hotkeySkip, default: .defaultSkip, from: defaults)
        self.shortcutOnFocusStart = defaults.string(forKey: UserDefaultsKeys.shortcutOnFocusStart) ?? ""
        self.shortcutOnBreakStart = defaults.string(forKey: UserDefaultsKeys.shortcutOnBreakStart) ?? ""
        self.shortcutOnSessionComplete = defaults.string(forKey: UserDefaultsKeys.shortcutOnSessionComplete) ?? ""
        self.mediaAutoPauseEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.mediaAutoPauseEnabled, default: false)
        self.calendarMeetingGuardEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.calendarMeetingGuardEnabled, default: true)
        self.breakBreathingGuideEnabled = Self.boolValue(defaults, key: UserDefaultsKeys.breakBreathingGuideEnabled, default: true)
        self.customPresets = TimerPreset.loadCustomPresets(from: defaults)
    }

    func resetHotkeysToDefaults() {
        hotkeyStartPause = .defaultStartPause
        hotkeyReset = .defaultReset
        hotkeySkip = .defaultSkip
    }

    func reloadFromDefaults() {
        pomodoroDuration = Self.intValue(defaults, key: UserDefaultsKeys.pomodoroDuration, default: Constants.defaultPomodoroDuration)
        shortBreakDuration = Self.intValue(defaults, key: UserDefaultsKeys.shortBreakDuration, default: Constants.defaultShortBreakDuration)
        longBreakDuration = Self.intValue(defaults, key: UserDefaultsKeys.longBreakDuration, default: Constants.defaultLongBreakDuration)
        sessionsUntilLongBreak = Self.intValue(defaults, key: UserDefaultsKeys.sessionsUntilLongBreak, default: Constants.defaultSessionsUntilLongBreak)
        dailyGoal = Self.intValue(defaults, key: UserDefaultsKeys.dailyGoal, default: Constants.defaultDailyGoal)
        ambientSoundMode = defaults.string(forKey: UserDefaultsKeys.ambientSoundMode) ?? AmbientSoundMode.off.rawValue
        floatingWidgetSize = defaults.string(forKey: UserDefaultsKeys.floatingWidgetSize) ?? FloatingWidgetSize.compact.rawValue
        openMainWindowOnLaunch = Self.boolValue(defaults, key: UserDefaultsKeys.openMainWindowOnLaunch, default: true)
        distractionGuardMode = defaults.string(forKey: UserDefaultsKeys.distractionGuardMode) ?? DistractionGuardMode.shield.rawValue
        blockedBundleIDs = defaults.string(forKey: UserDefaultsKeys.blockedBundleIDs) ?? ""
        customPresets = TimerPreset.loadCustomPresets(from: defaults)
    }

    private static func intValue(_ defaults: UserDefaults, key: String, default defaultValue: Int) -> Int {
        let val = defaults.integer(forKey: key)
        return val > 0 ? val : defaultValue
    }

    private static func intOrZeroValue(_ defaults: UserDefaults, key: String, default defaultValue: Int) -> Int {
        if let val = defaults.object(forKey: key) as? Int {
            return val
        }
        return defaultValue
    }

    private static func boolValue(_ defaults: UserDefaults, key: String, default defaultValue: Bool) -> Bool {
        if let val = defaults.object(forKey: key) as? Bool {
            return val
        }
        return defaultValue
    }

    private static func doubleValue(_ defaults: UserDefaults, key: String, default defaultValue: Double) -> Double {
        if let val = defaults.object(forKey: key) as? Double {
            return val
        }
        return defaultValue
    }

    func applyPreset(_ preset: TimerPreset) {
        pomodoroDuration = preset.focusMinutes
        shortBreakDuration = preset.shortBreakMinutes
        longBreakDuration = preset.longBreakMinutes
    }

    func saveCurrentAsPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = TimerPreset(
            name: trimmed,
            focusMinutes: pomodoroDuration,
            shortBreakMinutes: shortBreakDuration,
            longBreakMinutes: longBreakDuration
        )
        customPresets.append(preset)
        TimerPreset.saveCustomPresets(customPresets, to: defaults)
    }

    func deleteCustomPreset(_ preset: TimerPreset) {
        customPresets.removeAll { $0.id == preset.id }
        TimerPreset.saveCustomPresets(customPresets, to: defaults)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchAtLoginError = error.localizedDescription
            LoggingService.logError(.unknown("Launch at login toggle failed: \(error.localizedDescription)"), context: "SettingsViewModel")
        }
    }

#if !MAC_APP_STORE
    func checkForUpdates() async {
        isCheckingUpdates = true
        let result = await updateService.checkForUpdates()
        await MainActor.run {
            updateStatus = result
            isCheckingUpdates = false
        }
    }
#endif
}
