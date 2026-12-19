import Foundation
import SwiftUI

nonisolated enum UserDefaultsKeys {
    static let pomodoroDuration = "focusBar.timer.pomodoroDuration"
    static let shortBreakDuration = "focusBar.timer.shortBreakDuration"
    static let longBreakDuration = "focusBar.timer.longBreakDuration"
    static let sessionsUntilLongBreak = "focusBar.timer.sessionsUntilLongBreak"
    static let autoStartNextSession = "focusBar.timer.autoStartNextSession"
    static let autoStartBreaks = "focusBar.timer.autoStartBreaks"
    static let autoStartFocus = "focusBar.timer.autoStartFocus"
    static let overtimeEnabled = "focusBar.timer.overtimeEnabled"
    static let breakOverlayEnabled = "focusBar.timer.breakOverlayEnabled"
    static let breakOverlayStrictness = "focusBar.timer.breakOverlayStrictness"
    static let breakOverlayWarningSeconds = "focusBar.timer.breakOverlayWarningSeconds"
    static let breakOverlaySuppressInCalls = "focusBar.timer.breakOverlaySuppressInCalls"
    static let breakOverlayV2Migrated = "focusBar.migration.breakOverlayV2EnabledByDefault"
    static let customPresetsData = "focusBar.timer.customPresetsData"

    static let quickTaskTitle = "focusBar.session.quickTaskTitle"
    static let quickTaskTag = "focusBar.session.quickTaskTag"

    static let menuBarDisplayMode = "focusBar.display.menuBarMode"
    static let showEndTimeInMenuBar = "focusBar.display.showEndTime"
    static let openMainWindowOnLaunch = "focusBar.display.openMainWindowOnLaunch"

    static let floatingWidgetSize = "focusBar.floating.size"
    static let floatingWidgetOriginX = "focusBar.floating.originX"
    static let floatingWidgetOriginY = "focusBar.floating.originY"
    static let floatingWidgetLocked = "focusBar.floating.locked"

    static let soundEnabled = "focusBar.notifications.soundEnabled"
    static let bannerEnabled = "focusBar.notifications.bannerEnabled"
    static let focusEndSound = "focusBar.audio.focusEndSound"
    static let breakEndSound = "focusBar.audio.breakEndSound"
    static let soundVolume = "focusBar.audio.soundVolume"
    static let ambientSoundMode = "focusBar.audio.ambientSoundMode"
    static let ambientVolume = "focusBar.audio.ambientVolume"

    static let globalHotkeysEnabled = "focusBar.integrations.globalHotkeysEnabled"
    static let calendarSyncEnabled = "focusBar.integrations.calendarSyncEnabled"
    static let calendarName = "focusBar.integrations.calendarName"
    static let idleDetectionEnabled = "focusBar.integrations.idleDetectionEnabled"
    static let idleThresholdMinutes = "focusBar.integrations.idleThresholdMinutes"
    static let distractionGuardEnabled = "focusBar.integrations.distractionGuardEnabled"
    static let distractionGuardMode = "focusBar.integrations.distractionGuardMode"
    static let blockedBundleIDs = "focusBar.integrations.blockedBundleIDs"

    static let currentXP = "focusBar.gamification.currentXP"
    static let currentLevel = "focusBar.gamification.currentLevel"
    static let currentStreak = "focusBar.gamification.currentStreak"
    static let lastStreakDate = "focusBar.gamification.lastStreakDate"
    static let streakFreezesRemaining = "focusBar.gamification.streakFreezes"
    static let lastFreezeResetWeek = "focusBar.gamification.lastFreezeResetWeek"
    static let hasUsedStreakFreeze = "focusBar.gamification.hasUsedStreakFreeze"
    static let dailyGoal = "focusBar.gamification.dailyGoal"

    static let hasCompletedOnboarding = "focusBar.onboarding.hasCompletedOnboarding"

    // v3.0 Pro Features (100% Free)
    static let iCloudSyncEnabled = "focusBar.sync.iCloudEnabled"
    static let selectedProjectId = "focusBar.session.selectedProjectId"
    static let soundscapeMixData = "focusBar.audio.soundscapeMixData"
    static let customFocusChimePath = "focusBar.audio.customFocusChimePath"
    static let customBreakChimePath = "focusBar.audio.customBreakChimePath"
    static let hotkeyStartPause = "focusBar.hotkeys.startPause"
    static let hotkeyReset = "focusBar.hotkeys.reset"
    static let hotkeySkip = "focusBar.hotkeys.skip"
    static let shortcutOnFocusStart = "focusBar.automation.shortcutOnFocusStart"
    static let shortcutOnBreakStart = "focusBar.automation.shortcutOnBreakStart"
    static let shortcutOnSessionComplete = "focusBar.automation.shortcutOnSessionComplete"
    static let mediaAutoPauseEnabled = "focusBar.automation.mediaAutoPauseEnabled"
    static let calendarMeetingGuardEnabled = "focusBar.integrations.calendarMeetingGuardEnabled"
    static let breakBreathingGuideEnabled = "focusBar.timer.breakBreathingGuideEnabled"
}

enum MenuBarDisplayMode: String, CaseIterable {
    case icon = "icon"
    case timerText = "timerText"
    case progressBar = "progressBar"

    var displayName: String {
        switch self {
        case .icon: return "Icon Only"
        case .timerText: return "Timer Text"
        case .progressBar: return "Progress Bar"
        }
    }
}

enum ChimeSound: String, CaseIterable, Codable {
    case systemDefault
    case glass
    case ping
    case hero
    case submarine
    case tink
    case purr
    case none

    var displayName: String {
        switch self {
        case .systemDefault: return "System Default"
        case .glass: return "Glass"
        case .ping: return "Ping"
        case .hero: return "Hero"
        case .submarine: return "Submarine"
        case .tink: return "Tink"
        case .purr: return "Purr"
        case .none: return "Silent"
        }
    }

    var systemSoundName: String? {
        switch self {
        case .systemDefault: return "Glass"
        case .glass: return "Glass"
        case .ping: return "Ping"
        case .hero: return "Hero"
        case .submarine: return "Submarine"
        case .tink: return "Tink"
        case .purr: return "Purr"
        case .none: return nil
        }
    }
}

nonisolated enum AmbientSoundMode: String, CaseIterable, Codable, Sendable {
    case off
    case brownNoise
    case rain
    case swissTick
    case customMix

    var displayName: String {
        switch self {
        case .off: return "Off"
        case .brownNoise: return "Brown Noise"
        case .rain: return "Soft Rain"
        case .swissTick: return "Swiss Tick"
        case .customMix: return "Soundscape Mix"
        }
    }

    var symbolName: String {
        switch self {
        case .off: return "speaker.slash"
        case .brownNoise: return "waveform"
        case .rain: return "cloud.rain"
        case .swissTick: return "metronome"
        case .customMix: return "slider.horizontal.3"
        }
    }
}

nonisolated enum SoundscapeLayer: String, CaseIterable, Codable, Identifiable, Sendable {
    case brownNoise
    case pinkNoise
    case whiteNoise
    case rain
    case wind
    case fireplace
    case binauralGamma
    case swissTick

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .brownNoise: return "Brown Noise"
        case .pinkNoise: return "Pink Noise"
        case .whiteNoise: return "White Noise"
        case .rain: return "Soft Rain"
        case .wind: return "Gentle Wind"
        case .fireplace: return "Fireplace Crackle"
        case .binauralGamma: return "Binaural 40Hz Focus"
        case .swissTick: return "Swiss Tick"
        }
    }

    var symbolName: String {
        switch self {
        case .brownNoise: return "waveform"
        case .pinkNoise: return "waveform.path"
        case .whiteNoise: return "dot.radiowaves.left.and.right"
        case .rain: return "cloud.rain"
        case .wind: return "wind"
        case .fireplace: return "flame"
        case .binauralGamma: return "headphones"
        case .swissTick: return "metronome"
        }
    }
}

nonisolated struct SoundscapeMix: Codable, Equatable, Sendable {
    var levels: [String: Float]

    init(levels: [SoundscapeLayer: Float] = [:]) {
        var dict = [String: Float]()
        for (layer, value) in levels {
            dict[layer.rawValue] = min(max(value, 0), 1)
        }
        self.levels = dict
    }

    func level(for layer: SoundscapeLayer) -> Float {
        levels[layer.rawValue] ?? 0
    }

    mutating func setLevel(_ value: Float, for layer: SoundscapeLayer) {
        let clamped = min(max(value, 0), 1)
        if clamped <= 0.001 {
            levels.removeValue(forKey: layer.rawValue)
        } else {
            levels[layer.rawValue] = clamped
        }
    }

    var isSilent: Bool {
        levels.values.allSatisfy { $0 <= 0.001 }
    }

    static let deepRain = SoundscapeMix(levels: [.rain: 0.72, .brownNoise: 0.35, .wind: 0.2])
    static let cozyStudy = SoundscapeMix(levels: [.fireplace: 0.65, .rain: 0.45, .brownNoise: 0.2])
    static let gammaFocus = SoundscapeMix(levels: [.binauralGamma: 0.45, .pinkNoise: 0.35])
    static let swissDesk = SoundscapeMix(levels: [.swissTick: 0.55, .brownNoise: 0.22])

    static func load(from defaults: UserDefaults = .standard) -> SoundscapeMix {
        guard let data = defaults.data(forKey: UserDefaultsKeys.soundscapeMixData),
              let decoded = try? JSONDecoder().decode(SoundscapeMix.self, from: data) else {
            return .deepRain
        }
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: UserDefaultsKeys.soundscapeMixData)
        }
    }
}

nonisolated struct HotkeyBinding: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    var displayString: String {
        var parts = ""
        if (carbonModifiers & UInt32(0x1000)) != 0 { parts += "⌃" } // controlKey
        if (carbonModifiers & UInt32(0x0800)) != 0 { parts += "⌥" } // optionKey
        if (carbonModifiers & UInt32(0x0200)) != 0 { parts += "⇧" } // shiftKey
        if (carbonModifiers & UInt32(0x0100)) != 0 { parts += "⌘" } // cmdKey
        parts += Self.keyName(for: keyCode)
        return parts
    }

    static let defaultStartPause = HotkeyBinding(keyCode: 1, carbonModifiers: 0x1900) // Ctrl+Opt+Cmd+S
    static let defaultReset = HotkeyBinding(keyCode: 15, carbonModifiers: 0x1900)     // Ctrl+Opt+Cmd+R
    static let defaultSkip = HotkeyBinding(keyCode: 45, carbonModifiers: 0x1900)      // Ctrl+Opt+Cmd+N

    static func load(forKey key: String, default fallback: HotkeyBinding, from defaults: UserDefaults = .standard) -> HotkeyBinding {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(HotkeyBinding.self, from: data) else {
            return fallback
        }
        return decoded
    }

    func save(forKey key: String, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: key)
        }
    }

    static func keyName(for keyCode: UInt32) -> String {
        let map: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
            20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
            29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩", 37: "L",
            38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
            47: ".", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋",
            123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        return map[keyCode] ?? "Key(\(keyCode))"
    }
}

struct TimerPreset: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var focusMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int

    init(
        id: UUID = UUID(),
        name: String,
        focusMinutes: Int,
        shortBreakMinutes: Int,
        longBreakMinutes: Int = 15
    ) {
        self.id = id
        self.name = name
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
    }

    static let builtInDefaults: [TimerPreset] = [
        TimerPreset(name: "Classic 25/5", focusMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15),
        TimerPreset(name: "Deep 50/10", focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20),
        TimerPreset(name: "Sprint 15/3", focusMinutes: 15, shortBreakMinutes: 3, longBreakMinutes: 10),
        TimerPreset(name: "Ultradian 90/20", focusMinutes: 90, shortBreakMinutes: 20, longBreakMinutes: 30),
    ]

    static func loadCustomPresets(from defaults: UserDefaults = .standard) -> [TimerPreset] {
        guard let data = defaults.data(forKey: UserDefaultsKeys.customPresetsData) else { return [] }
        return (try? JSONDecoder().decode([TimerPreset].self, from: data)) ?? []
    }

    static func saveCustomPresets(_ presets: [TimerPreset], to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(presets) {
            defaults.set(data, forKey: UserDefaultsKeys.customPresetsData)
        }
    }
}

enum FloatingWidgetSize: String, CaseIterable, Codable {
    case micro
    case compact
    case expanded

    var displayName: String {
        switch self {
        case .micro: return "Micro (Ring Only)"
        case .compact: return "Compact (Pill)"
        case .expanded: return "Expanded (Dial)"
        }
    }

    var dimensions: CGSize {
        switch self {
        case .micro: return CGSize(width: 56, height: 56)
        case .compact: return CGSize(width: 224, height: 54)
        case .expanded: return CGSize(width: 176, height: 204)
        }
    }
}

enum DistractionGuardMode: String, CaseIterable, Codable, Sendable {
    case nudge
    case shield
    case autoHide

    var displayName: String {
        switch self {
        case .nudge: return "Notification Nudge"
        case .shield: return "Focus Shield"
        case .autoHide: return "Shield + Auto-Hide"
        }
    }

    var description: String {
        switch self {
        case .nudge:
            return "Sends a gentle notification reminder when a distracting app activates."
        case .shield:
            return "Shows a floating Stay Focused shield with Return to Focus and Allow 2m."
        case .autoHide:
            return "Automatically hides the distracting app and shows the Focus Shield."
        }
    }
}

enum BreakOverlayStrictness: String, CaseIterable, Codable {
    case soft
    case friction
    case hardcore

    var displayName: String {
        switch self {
        case .soft: return "Soft"
        case .friction: return "Friction"
        case .hardcore: return "Hardcore"
        }
    }

    var description: String {
        switch self {
        case .soft:
            return "Instant Skip button or Esc to dismiss."
        case .friction:
            return "1 snooze (+5m) and 3-second hold-to-skip."
        case .hardcore:
            return "Unskippable until 00:00 (emergency: Cmd+Opt+Shift+Esc)."
        }
    }
}
