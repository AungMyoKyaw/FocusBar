import Foundation
import SwiftUI
import SwiftData

@Observable
final class GamificationViewModel {
    let gamificationService = GamificationService()
    let streakService: StreakService
    private let defaults: UserDefaults

    var currentXP: Int {
        didSet { defaults.set(currentXP, forKey: UserDefaultsKeys.currentXP) }
    }
    var currentLevel: Int {
        didSet { defaults.set(currentLevel, forKey: UserDefaultsKeys.currentLevel) }
    }
    var currentStreak: Int
    var lastEarnedXP: Int = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.streakService = StreakService(defaults: defaults)
        self.currentXP = defaults.integer(forKey: UserDefaultsKeys.currentXP)
        let storedLevel = defaults.integer(forKey: UserDefaultsKeys.currentLevel)
        self.currentLevel = storedLevel > 0 ? storedLevel : 1
        self.currentStreak = defaults.integer(forKey: UserDefaultsKeys.currentStreak)
    }

    func reloadFromDefaults() {
        currentXP = defaults.integer(forKey: UserDefaultsKeys.currentXP)
        let storedLevel = defaults.integer(forKey: UserDefaultsKeys.currentLevel)
        currentLevel = storedLevel > 0 ? storedLevel : 1
        currentStreak = streakService.currentStreak
        lastEarnedXP = 0
    }

    var levelTitle: String {
        gamificationService.levelForXP(currentXP).title
    }

    var xpForNextLevel: Int {
        gamificationService.xpForNextLevel(currentXP: currentXP)
    }

    var xpProgress: Double {
        let currentLevelXP = Constants.levels.last(where: { $0.xpRequired <= currentXP })?.xpRequired ?? 0
        let nextLevelXP = xpForNextLevel
        guard nextLevelXP > currentLevelXP else { return 1.0 }
        return Double(currentXP - currentLevelXP) / Double(nextLevelXP - currentLevelXP)
    }

    @discardableResult
    func processSessionComplete(
        sessionType: SessionType,
        durationSeconds: Int,
        dailyPomodoros: Int,
        modelContext: ModelContext,
        notificationService: NotificationService
    ) -> Int {
        let dailyGoal = streakService.dailyGoal
        let dailyGoalJustMet = sessionType == .pomodoro && dailyPomodoros >= dailyGoal && !streakService.hasMetGoalToday

        let xpResult = gamificationService.calculateXP(
            sessionType: sessionType,
            streakDays: streakService.currentStreak,
            level: currentLevel,
            dailyGoalJustMet: dailyGoalJustMet
        )

        currentXP += xpResult.totalXP
        lastEarnedXP = xpResult.totalXP

        if dailyGoalJustMet {
            streakService.incrementStreak()
            currentStreak = streakService.currentStreak
            notificationService.sendDailyGoalMet(streak: streakService.currentStreak)
        }

        let initialLevel = currentLevel
        var latestLevel = gamificationService.levelForXP(currentXP)
        if latestLevel.level > currentLevel {
            currentLevel = latestLevel.level
        }

        evaluateAndUnlockAchievements(
            dailyPomodoros: dailyPomodoros,
            modelContext: modelContext,
            notificationService: notificationService
        )

        latestLevel = gamificationService.levelForXP(currentXP)
        if latestLevel.level > currentLevel {
            currentLevel = latestLevel.level
        }
        if currentLevel > initialLevel {
            notificationService.sendLevelUp(level: latestLevel.level, title: latestLevel.title)
        }

        updateDailyStats(
            xpEarned: xpResult.totalXP,
            sessionType: sessionType,
            durationSeconds: durationSeconds,
            modelContext: modelContext
        )
        return xpResult.totalXP
    }

    func checkStreakOnLaunch() {
        streakService.checkAndUpdateStreak()
        currentStreak = streakService.currentStreak
    }

    private func evaluateAndUnlockAchievements(
        dailyPomodoros: Int,
        modelContext: ModelContext,
        notificationService: NotificationService
    ) {
        let pomodoroType = SessionType.pomodoro.rawValue
        let sessionDescriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.completed == true && $0.type == pomodoroType }
        )
        let completedPomodoros: [Session]
        do {
            completedPomodoros = try modelContext.fetch(sessionDescriptor)
        } catch {
            LoggingService.logError(.dataError("Failed to fetch sessions for achievements: \(error.localizedDescription)"), context: "evaluateAndUnlockAchievements")
            return
        }

        let achievementDescriptor = FetchDescriptor<Achievement>()
        let existingAchievements: [Achievement]
        do {
            existingAchievements = try modelContext.fetch(achievementDescriptor)
        } catch {
            LoggingService.logError(.dataError("Failed to fetch achievements: \(error.localizedDescription)"), context: "evaluateAndUnlockAchievements")
            return
        }
        let alreadyUnlocked = Set(existingAchievements.map(\.type))

        let calendar = Calendar.current
        let now = Date()
        let sessionHour = calendar.component(.hour, from: now)
        let isWeekend = calendar.isDateInWeekend(now)
        let weekendSessions = completedPomodoros.filter { calendar.isDateInWeekend($0.startTime) }.count
        let linkedSessions = completedPomodoros.filter { $0.reminderId != nil }.count

        let unlocks = gamificationService.evaluateAchievements(
            totalPomodoros: completedPomodoros.count,
            currentStreak: streakService.currentStreak,
            dailyPomodoros: dailyPomodoros,
            sessionHour: sessionHour,
            isWeekend: isWeekend,
            linkedSessions: linkedSessions,
            currentLevel: currentLevel,
            weekendSessions: weekendSessions,
            usedStreakFreeze: streakService.hasUsedStreakFreeze,
            alreadyUnlocked: alreadyUnlocked
        )

        for unlock in unlocks {
            let achievement = Achievement(type: unlock.achievementId)
            modelContext.insert(achievement)
            currentXP += unlock.xpBonus
            notificationService.sendAchievementUnlocked(title: unlock.title, xpBonus: unlock.xpBonus)
        }
    }

    private func updateDailyStats(
        xpEarned: Int,
        sessionType: SessionType,
        durationSeconds: Int,
        modelContext: ModelContext
    ) {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        let focusMinutes = max(1, durationSeconds / 60)

        let descriptor = FetchDescriptor<DailyStats>(
            predicate: #Predicate { $0.date >= today && $0.date < tomorrow }
        )

        do {
            if let existing = try modelContext.fetch(descriptor).first {
                if sessionType == .pomodoro {
                    existing.pomodorosCompleted += 1
                    existing.totalFocusMinutes += focusMinutes
                }
                existing.xpEarned += xpEarned
                existing.streakMaintained = streakService.currentStreak > 0
            } else {
                let stats = DailyStats(date: today)
                if sessionType == .pomodoro {
                    stats.pomodorosCompleted = 1
                    stats.totalFocusMinutes = focusMinutes
                }
                stats.xpEarned = xpEarned
                stats.streakMaintained = streakService.currentStreak > 0
                modelContext.insert(stats)
            }
            try modelContext.save()
        } catch {
            LoggingService.logError(.dataError("Failed to update daily stats: \(error.localizedDescription)"), context: "updateDailyStats")
        }
    }
}
