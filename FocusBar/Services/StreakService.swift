import Foundation

final class StreakService {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasUsedStreakFreeze: Bool {
        defaults.bool(forKey: UserDefaultsKeys.hasUsedStreakFreeze)
    }

    var currentStreak: Int {
        get { defaults.integer(forKey: UserDefaultsKeys.currentStreak) }
        set { defaults.set(newValue, forKey: UserDefaultsKeys.currentStreak) }
    }

    var streakFreezesRemaining: Int {
        get {
            let val = defaults.integer(forKey: UserDefaultsKeys.streakFreezesRemaining)
            return val > 0 || defaults.object(forKey: UserDefaultsKeys.streakFreezesRemaining) != nil ? val : Constants.weeklyStreakFreezes
        }
        set { defaults.set(newValue, forKey: UserDefaultsKeys.streakFreezesRemaining) }
    }

    var lastStreakDate: String {
        get { defaults.string(forKey: UserDefaultsKeys.lastStreakDate) ?? "" }
        set { defaults.set(newValue, forKey: UserDefaultsKeys.lastStreakDate) }
    }

    var dailyGoal: Int {
        let val = defaults.integer(forKey: UserDefaultsKeys.dailyGoal)
        return val > 0 ? val : Constants.defaultDailyGoal
    }

    func recordDailyGoalMet() {
        let today = todayString()
        lastStreakDate = today
    }

    func checkAndUpdateStreak() {
        resetWeeklyFreezesIfNeeded()

        let today = todayString()
        let yesterday = yesterdayString()

        if lastStreakDate == today {
            return
        }

        if lastStreakDate == yesterday {
            return
        }

        if lastStreakDate.isEmpty {
            return
        }

        guard currentStreak > 0 else {
            return
        }

        if useStreakFreeze() {
            lastStreakDate = yesterday
            LoggingService.logInfo("Streak freeze auto-applied, streak preserved at \(currentStreak)", category: .gamification)
            return
        }

        LoggingService.logInfo("Streak broken, resetting from \(currentStreak) to 0", category: .gamification)
        currentStreak = 0
        lastStreakDate = ""
    }

    func incrementStreak() {
        currentStreak += 1
        LoggingService.logInfo("Streak incremented to \(currentStreak)", category: .gamification)
        recordDailyGoalMet()
    }

    func useStreakFreeze() -> Bool {
        if streakFreezesRemaining > 0 {
            streakFreezesRemaining -= 1
            defaults.set(true, forKey: UserDefaultsKeys.hasUsedStreakFreeze)
            LoggingService.logInfo("Streak freeze used, \(streakFreezesRemaining) remaining", category: .gamification)
            return true
        }
        return false
    }

    private func resetWeeklyFreezesIfNeeded() {
        let currentWeek = Calendar.current.component(.weekOfYear, from: Date())
        let lastResetWeek = defaults.integer(forKey: UserDefaultsKeys.lastFreezeResetWeek)
        if currentWeek != lastResetWeek {
            streakFreezesRemaining = Constants.weeklyStreakFreezes
            defaults.set(currentWeek, forKey: UserDefaultsKeys.lastFreezeResetWeek)
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func todayString() -> String {
        Self.dayFormatter.string(from: Date())
    }

    private func yesterdayString() -> String {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        return Self.dayFormatter.string(from: yesterday)
    }
}
