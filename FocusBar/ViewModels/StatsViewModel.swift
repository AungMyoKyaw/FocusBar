import Foundation
import SwiftData

struct HeatmapDayCell: Equatable, Identifiable {
    let date: Date
    let count: Int
    let isFuture: Bool

    var id: Date { date }
}

struct HeatmapWeekColumn: Equatable, Identifiable {
    let id: Int
    let monthLabel: String?
    let days: [HeatmapDayCell]
}

@Observable
final class StatsViewModel {
    var timeRange: TimeRange = .weekly
    var sessions: [Session] = []
    var allSessionsForHeatmap: [Session] = []
    var dailyStats: [DailyStats] = []
    var currentError: AppError?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    enum TimeRange: String, CaseIterable {
        case daily = "Today"
        case weekly = "This Week"
        case monthly = "This Month"
        case yearly = "This Year"
        case allTime = "All Time"
    }

    func loadStats(modelContext: ModelContext) {
        currentError = nil
        let startDate: Date
        let now = Date()
        let cal = Calendar.current

        switch timeRange {
        case .daily:
            startDate = cal.startOfDay(for: now)
        case .weekly:
            startDate = cal.date(byAdding: .day, value: -7, to: now) ?? now
        case .monthly:
            startDate = cal.date(byAdding: .month, value: -1, to: now) ?? now
        case .yearly:
            startDate = cal.date(byAdding: .year, value: -1, to: now) ?? now
        case .allTime:
            startDate = Date.distantPast
        }

        let sessionDescriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.startTime >= startDate && $0.completed == true },
            sortBy: [SortDescriptor(\.startTime, order: .reverse)]
        )
        do {
            sessions = try modelContext.fetch(sessionDescriptor)
        } catch {
            let appError = AppError.dataError("Failed to load sessions: \(error.localizedDescription)")
            LoggingService.logError(appError, context: "StatsViewModel.loadStats")
            currentError = appError
            sessions = []
        }

        let heatmapStart = cal.date(byAdding: .day, value: -189, to: cal.startOfDay(for: now)) ?? now
        let heatmapDescriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.startTime >= heatmapStart && $0.completed == true }
        )
        do {
            allSessionsForHeatmap = try modelContext.fetch(heatmapDescriptor)
        } catch {
            let appError = AppError.dataError("Failed to load heatmap sessions: \(error.localizedDescription)")
            LoggingService.logError(appError, context: "StatsViewModel.loadStats")
            currentError = currentError ?? appError
            allSessionsForHeatmap = []
        }

        let statsDescriptor = FetchDescriptor<DailyStats>(
            predicate: #Predicate { $0.date >= startDate },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        do {
            dailyStats = try modelContext.fetch(statsDescriptor)
        } catch {
            let appError = AppError.dataError("Failed to load daily stats: \(error.localizedDescription)")
            LoggingService.logError(appError, context: "StatsViewModel.loadStats")
            currentError = currentError ?? appError
            dailyStats = []
        }
    }

    func deleteSession(_ session: Session, modelContext: ModelContext) {
        modelContext.delete(session)
        do {
            try modelContext.save()
            loadStats(modelContext: modelContext)
        } catch {
            currentError = .dataError("Failed to delete session: \(error.localizedDescription)")
        }
    }

    func addManualSession(
        durationMinutes: Int,
        taskTitle: String,
        tag: String,
        notes: String,
        date: Date,
        modelContext: ModelContext
    ) {
        let clampedMinutes = min(max(durationMinutes, 1), 240)
        let session = Session(
            startTime: date,
            duration: clampedMinutes * 60,
            type: .pomodoro,
            completed: true,
            reminderId: nil,
            reminderTitle: nil,
            xpEarned: 0,
            taskTitle: taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : taskTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            tag: tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : tag.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines),
            overtimeSeconds: 0
        )
        session.endTime = date.addingTimeInterval(TimeInterval(clampedMinutes * 60))
        modelContext.insert(session)
        do {
            try modelContext.save()
            loadStats(modelContext: modelContext)
        } catch {
            currentError = .dataError("Failed to save manual session: \(error.localizedDescription)")
        }
    }

    var completedPomodoros: [Session] {
        sessions.filter { $0.type == SessionType.pomodoro.rawValue }
    }

    var totalFocusHours: Double {
        let seconds = completedPomodoros.reduce(0) { $0 + $1.duration }
        return Double(seconds) / 3600.0
    }

    var totalSessions: Int { completedPomodoros.count }

    var averageSessionMinutes: Int {
        let pomodoros = completedPomodoros
        guard !pomodoros.isEmpty else { return 0 }
        return pomodoros.reduce(0) { $0 + $1.duration } / pomodoros.count / 60
    }

    var bestDayPomodoros: Int {
        let fromStats = dailyStats.map(\.pomodorosCompleted).max() ?? 0
        let cal = Calendar.current
        let grouped = Dictionary(grouping: completedPomodoros) { cal.startOfDay(for: $0.startTime) }
        let fromSessions = grouped.values.map(\.count).max() ?? 0
        return max(fromStats, fromSessions)
    }

    var focusScore: Int {
        guard !completedPomodoros.isEmpty else { return 0 }
        let storedGoal = defaults.integer(forKey: UserDefaultsKeys.dailyGoal)
        let dailyGoal = storedGoal > 0 ? storedGoal : Constants.defaultDailyGoal
        let daysSpan: Double = switch timeRange {
        case .daily: 1
        case .weekly: 7
        case .monthly: 30
        case .yearly: 365
        case .allTime: max(1, Double(Set(completedPomodoros.map { Calendar.current.startOfDay(for: $0.startTime) }).count))
        }
        let targetSessions = Double(dailyGoal) * daysSpan
        let volumeRatio = min(1.0, Double(completedPomodoros.count) / max(1, targetSessions))
        let avgDurationRatio = min(1.0, Double(averageSessionMinutes) / 25.0)
        return min(100, max(1, Int(((volumeRatio * 0.7) + (avgDurationRatio * 0.3)) * 100.0)))
    }

    var projectBreakdown: [(name: String, minutes: Int)] {
        var breakdown = [String: Int]()
        for session in completedPomodoros {
            let key = session.projectName ?? session.tag.map { "#\($0)" } ?? "Unassigned"
            breakdown[key, default: 0] += max(1, session.duration / 60)
        }
        return breakdown.map { (name: $0.key, minutes: $0.value) }
            .sorted { $0.minutes > $1.minutes }
    }

    var focusByHour: [(hour: Int, count: Int)] {
        var hourCounts = [Int: Int]()
        for session in completedPomodoros {
            let hour = Calendar.current.component(.hour, from: session.startTime)
            hourCounts[hour, default: 0] += 1
        }
        return (0..<24).map { (hour: $0, count: hourCounts[$0] ?? 0) }
    }

    var taskBreakdown: [(title: String, minutes: Int)] {
        var breakdown = [String: Int]()
        for session in completedPomodoros {
            let title = session.displayTaskTitle
            breakdown[title, default: 0] += max(1, session.duration / 60)
        }
        return breakdown.map { (title: $0.key, minutes: $0.value) }
            .sorted { $0.minutes > $1.minutes }
    }

    private static let heatmapMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM"
        return formatter
    }()

    var heatmapWeeks: [HeatmapWeekColumn] {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        let today = cal.startOfDay(for: Date())
        var countsByDay = [Date: Int]()
        for session in allSessionsForHeatmap where session.type == SessionType.pomodoro.rawValue {
            let day = cal.startOfDay(for: session.startTime)
            countsByDay[day, default: 0] += 1
        }

        let currentWeekInterval = cal.dateInterval(of: .weekOfYear, for: today)
        let currentWeekStart = currentWeekInterval?.start ?? today
        let weekCount = 26

        var rawWeeks = [(start: Date, days: [HeatmapDayCell], monthLabel: String?)]()
        var previousMonth: Int?

        for index in (0..<weekCount).reversed() {
            guard let weekStart = cal.date(byAdding: .weekOfYear, value: -index, to: currentWeekStart) else {
                continue
            }
            var days = [HeatmapDayCell]()
            for dayOffset in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: dayOffset, to: weekStart) else {
                    continue
                }
                let dayStart = cal.startOfDay(for: day)
                let isFuture = dayStart > today
                days.append(HeatmapDayCell(date: dayStart, count: isFuture ? 0 : (countsByDay[dayStart] ?? 0), isFuture: isFuture))
            }

            let month = cal.component(.month, from: weekStart)
            let label: String?
            if month != previousMonth {
                label = Self.heatmapMonthFormatter.string(from: weekStart)
                previousMonth = month
            } else {
                label = nil
            }
            rawWeeks.append((start: weekStart, days: days, monthLabel: label))
        }

        // Prevent adjacent month-label overlap when column 1 starts a new month right next to column 0.
        if rawWeeks.count >= 2, rawWeeks[1].monthLabel != nil {
            rawWeeks[0].monthLabel = nil
        }

        return rawWeeks.enumerated().map { idx, week in
            HeatmapWeekColumn(id: idx, monthLabel: week.monthLabel, days: week.days)
        }
    }

    var heatmapDays: [(date: Date, count: Int)] {
        let nonFuture = heatmapWeeks.flatMap(\.days).filter { !$0.isFuture }
        return nonFuture.map { (date: $0.date, count: $0.count) }
    }
}
