import Foundation

final class StreakService {
    private let defaults: UserDefaults
    private let now: () -> Date

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }) {
        self.defaults = defaults
        self.now = now
    }

    var hasUsedStreakFreeze: Bool {
        defaults.bool(forKey: UserDefaultsKeys.hasUsedStreakFreeze)
    }

    var hasMetGoalToday: Bool {
        lastStreakDate == todayString()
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

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now())
        if let parsedLastDate = Self.dayFormatter.date(from: lastStreakDate) {
            let lastStart = cal.startOfDay(for: parsedLastDate)
            let dayGap = cal.dateComponents([.day], from: lastStart, to: todayStart).day ?? Int.max
            if dayGap == 2, useStreakFreeze() {
                lastStreakDate = yesterday
                LoggingService.logInfo("Streak freeze auto-applied, streak preserved at \(currentStreak)", category: .gamification)
                return
            }
        }

        LoggingService.logInfo("Streak broken, resetting from \(currentStreak) to 0", category: .gamification)
        currentStreak = 0
        lastStreakDate = ""
    }

    func incrementStreak() {
        guard !hasMetGoalToday else { return }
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
        let currentDate = now()
        let cal = Calendar.current
        let currentWeek = cal.component(.weekOfYear, from: currentDate)
        let currentYear = cal.component(.yearForWeekOfYear, from: currentDate)
        let weekToken = currentYear * 100 + currentWeek
        let lastResetWeek = defaults.integer(forKey: UserDefaultsKeys.lastFreezeResetWeek)
        if lastResetWeek != weekToken {
            if lastResetWeek == currentWeek {
                defaults.set(weekToken, forKey: UserDefaultsKeys.lastFreezeResetWeek)
            } else {
                streakFreezesRemaining = Constants.weeklyStreakFreezes
                defaults.set(weekToken, forKey: UserDefaultsKeys.lastFreezeResetWeek)
            }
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
        Self.dayFormatter.string(from: now())
    }

    private func yesterdayString() -> String {
        let currentDate = now()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: currentDate) ?? currentDate
        return Self.dayFormatter.string(from: yesterday)
    }
}
