import Foundation
import SwiftData
import AppKit
import UniformTypeIdentifiers

struct ImportSummary: Equatable {
    let sessionsImported: Int
    let achievementsImported: Int
    let dailyStatsImported: Int
}

final class ExportService {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func encodeExportData(
        sessions: [Session],
        achievements: [Achievement],
        dailyStats: [DailyStats],
        projects: [Project] = []
    ) throws -> Data {
        let exportData = ExportData(
            exportDate: ISO8601DateFormatter().string(from: Date()),
            sessions: sessions.map { SessionExport(session: $0) },
            achievements: achievements.map { AchievementExport(achievement: $0) },
            dailyStats: dailyStats.map { DailyStatsExport(stats: $0) },
            projects: projects.map { ProjectExport(project: $0) },
            preferences: exportPreferences()
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            return try encoder.encode(exportData)
        } catch {
            LoggingService.logError(.exportFailed("Encoding failed: \(error.localizedDescription)"), context: "exportAll")
            throw AppError.exportFailed("Failed to encode export data: \(error.localizedDescription)")
        }
    }

    func decodeExportData(_ data: Data) throws -> ExportData {
        do {
            return try JSONDecoder().decode(ExportData.self, from: data)
        } catch {
            throw AppError.dataError("Invalid FocusBar backup file: \(error.localizedDescription)")
        }
    }

    func encodeCSV(sessions: [Session]) -> String {
        var lines = ["id,start_time,end_time,duration_seconds,overtime_seconds,type,completed,task_title,tag,reminder_title,notes,xp_earned"]
        let fmt = ISO8601DateFormatter()
        for session in sessions {
            let fields: [String] = [
                session.id.uuidString,
                fmt.string(from: session.startTime),
                session.endTime.map { fmt.string(from: $0) } ?? "",
                "\(session.duration)",
                "\(session.overtimeSeconds)",
                session.type,
                session.completed ? "true" : "false",
                csvEscape(session.taskTitle ?? ""),
                csvEscape(session.tag ?? ""),
                csvEscape(session.reminderTitle ?? ""),
                csvEscape(session.notes ?? ""),
                "\(session.xpEarned)"
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    @MainActor
    private func presentModalPanel(_ panel: NSSavePanel) async -> NSApplication.ModalResponse {
        let hostWindow = [NSApp.keyWindow, NSApp.mainWindow]
            .compactMap { $0 }
            .first { $0.isVisible && !$0.className.contains("Popover") }
        if let hostWindow {
            hostWindow.makeFirstResponder(nil)
            return await panel.beginSheetModal(for: hostWindow)
        }
        return panel.runModal()
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    func exportAll(
        sessions: [Session],
        achievements: [Achievement],
        dailyStats: [DailyStats],
        projects: [Project] = []
    ) async throws -> URL? {
        LoggingService.logInfo("Starting data export (\(sessions.count) sessions, \(achievements.count) achievements, \(dailyStats.count) daily stats)", category: .data)

        let data = try encodeExportData(
            sessions: sessions,
            achievements: achievements,
            dailyStats: dailyStats,
            projects: projects
        )

        let panel = NSSavePanel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "focusbar-export-\(formatter.string(from: Date())).json"
        panel.allowedContentTypes = [.json]

        let response = await presentModalPanel(panel)
        guard response == .OK, let url = panel.url else {
            LoggingService.logInfo("Export cancelled by user", category: .data)
            return nil
        }

        do {
            try data.write(to: url)
            LoggingService.logInfo("Export saved to \(url.path)", category: .data)
            return url
        } catch {
            LoggingService.logError(.exportFailed("Write failed: \(error.localizedDescription)"), context: "exportAll")
            throw AppError.exportFailed("Failed to write export file: \(error.localizedDescription)")
        }
    }

    func encodeMarkdown(sessions: [Session], dailyStats: [DailyStats]) -> String {
        let completedPomodoros = sessions.filter { $0.completed && $0.type == SessionType.pomodoro.rawValue }
        let totalMinutes = completedPomodoros.reduce(0) { $0 + max(1, $1.duration / 60) }
        let totalHours = Double(totalMinutes) / 60.0

        var lines: [String] = []
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short

        lines.append("# FocusBar Report")
        lines.append("")
        lines.append("- **Generated**: \(df.string(from: Date()))")
        lines.append("- **Completed Focus Sessions**: \(completedPomodoros.count)")
        lines.append(String(format: "- **Total Focus Time**: %.1f hours (%d minutes)", totalHours, totalMinutes))
        lines.append("")

        var byProject: [String: Int] = [:]
        for session in completedPomodoros {
            let key = session.projectName ?? session.tag.map { "#\($0)" } ?? "Unassigned"
            byProject[key, default: 0] += max(1, session.duration / 60)
        }
        if !byProject.isEmpty {
            lines.append("## Breakdown by Project / Tag")
            lines.append("")
            lines.append("| Project / Tag | Focus Time |")
            lines.append("| :--- | ---: |")
            for (name, mins) in byProject.sorted(by: { $0.value > $1.value }) {
                lines.append("| \(name) | \(mins) min |")
            }
            lines.append("")
        }

        if !completedPomodoros.isEmpty {
            lines.append("## Recent Sessions")
            lines.append("")
            lines.append("| Date | Task | Project | Duration |")
            lines.append("| :--- | :--- | :--- | ---: |")
            for session in completedPomodoros.sorted(by: { $0.startTime > $1.startTime }).prefix(50) {
                let task = session.displayTaskTitle.replacingOccurrences(of: "|", with: "/")
                let proj = (session.projectName ?? "—").replacingOccurrences(of: "|", with: "/")
                lines.append("| \(df.string(from: session.startTime)) | \(task) | \(proj) | \(max(1, session.duration / 60))m |")
            }
        }
        return lines.joined(separator: "\n")
    }

    func exportMarkdown(sessions: [Session], dailyStats: [DailyStats]) async throws -> URL? {
        let md = encodeMarkdown(sessions: sessions, dailyStats: dailyStats)
        guard let data = md.data(using: .utf8) else {
            throw AppError.exportFailed("Failed to encode Markdown UTF-8 data")
        }

        let panel = NSSavePanel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "focusbar-report-\(formatter.string(from: Date())).md"
        panel.allowedContentTypes = [.plainText]

        let response = await presentModalPanel(panel)
        guard response == .OK, let url = panel.url else { return nil }

        do {
            try data.write(to: url)
            return url
        } catch {
            throw AppError.exportFailed("Failed to write Markdown report: \(error.localizedDescription)")
        }
    }

    func exportCSV(sessions: [Session]) async throws -> URL? {
        let csv = encodeCSV(sessions: sessions)
        guard let data = csv.data(using: .utf8) else {
            throw AppError.exportFailed("Failed to encode CSV UTF-8 data")
        }

        let panel = NSSavePanel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "focusbar-sessions-\(formatter.string(from: Date())).csv"
        panel.allowedContentTypes = [.commaSeparatedText]

        let response = await presentModalPanel(panel)
        guard response == .OK, let url = panel.url else { return nil }

        do {
            try data.write(to: url)
            return url
        } catch {
            throw AppError.exportFailed("Failed to write CSV file: \(error.localizedDescription)")
        }
    }

    func importFromJSON(modelContext: ModelContext) async throws -> ImportSummary? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false

        let response = await presentModalPanel(panel)
        guard response == .OK, let url = panel.url else { return nil }

        let data = try Data(contentsOf: url)
        let exportData = try decodeExportData(data)
        return try applyImport(exportData, modelContext: modelContext)
    }

    func applyImport(_ exportData: ExportData, modelContext: ModelContext) throws -> ImportSummary {
        let iso = ISO8601DateFormatter()
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "yyyy-MM-dd"

        let existingSessions = try modelContext.fetch(FetchDescriptor<Session>())
        let existingIDs = Set(existingSessions.map(\.id))

        let existingAchievements = try modelContext.fetch(FetchDescriptor<Achievement>())
        let existingAchievementTypes = Set(existingAchievements.map(\.type))

        let existingStats = try modelContext.fetch(FetchDescriptor<DailyStats>())
        let existingStatDays = Set(existingStats.map { dayFmt.string(from: $0.date) })

        let existingProjects = try modelContext.fetch(FetchDescriptor<Project>())
        let existingProjectIDs = Set(existingProjects.map(\.id))

        for item in exportData.projects ?? [] {
            guard let parsedID = UUID(uuidString: item.id), !existingProjectIDs.contains(parsedID) else { continue }
            let createdAt = iso.date(from: item.createdAt) ?? Date()
            let project = Project(
                id: parsedID,
                name: String(item.name.prefix(120)),
                colorHex: item.colorHex,
                symbolName: item.symbolName,
                weeklyGoalMinutes: max(1, item.weeklyGoalMinutes),
                isArchived: item.isArchived,
                createdAt: createdAt
            )
            modelContext.insert(project)
        }

        var sessionsAdded = 0
        for item in exportData.sessions {
            let parsedID = UUID(uuidString: item.id) ?? UUID()
            guard !existingIDs.contains(parsedID) else { continue }
            let start = iso.date(from: item.startTime) ?? Date()
            let sessionType = SessionType(rawValue: item.type) ?? .pomodoro
            let session = Session(
                startTime: start,
                duration: max(0, item.duration),
                type: sessionType,
                completed: item.completed,
                reminderId: nil,
                reminderTitle: item.reminderTitle,
                xpEarned: max(0, item.xpEarned),
                taskTitle: item.taskTitle,
                tag: item.tag,
                notes: item.notes,
                overtimeSeconds: max(0, item.overtimeSeconds ?? 0),
                projectId: item.projectId.flatMap(UUID.init(uuidString:)),
                projectName: item.projectName
            )
            session.id = parsedID
            session.endTime = item.endTime.flatMap { iso.date(from: $0) }
            modelContext.insert(session)
            sessionsAdded += 1
        }

        var achievementsAdded = 0
        for item in exportData.achievements {
            guard !existingAchievementTypes.contains(item.type) else { continue }
            let unlocked = iso.date(from: item.unlockedAt) ?? Date()
            let achievement = Achievement(type: item.type, unlockedAt: unlocked)
            modelContext.insert(achievement)
            achievementsAdded += 1
        }

        var statsAdded = 0
        for item in exportData.dailyStats {
            guard !existingStatDays.contains(item.date) else { continue }
            let date = dayFmt.date(from: item.date) ?? Date()
            let completed = max(0, item.pomodorosCompleted)
            let stats = DailyStats(
                date: date,
                pomodorosCompleted: completed,
                totalFocusMinutes: max(0, item.totalFocusMinutes),
                streakMaintained: item.streakMaintained ?? (completed > 0),
                xpEarned: max(0, item.xpEarned)
            )
            modelContext.insert(stats)
            statsAdded += 1
        }

        try modelContext.save()

        let intKeys = [
            UserDefaultsKeys.pomodoroDuration,
            UserDefaultsKeys.shortBreakDuration,
            UserDefaultsKeys.longBreakDuration,
            UserDefaultsKeys.sessionsUntilLongBreak,
            UserDefaultsKeys.dailyGoal,
            UserDefaultsKeys.currentXP,
            UserDefaultsKeys.currentLevel,
            UserDefaultsKeys.currentStreak,
        ]
        for key in intKeys {
            if let str = exportData.preferences[key], let val = Int(str) {
                defaults.set(val, forKey: key)
            }
        }

        return ImportSummary(
            sessionsImported: sessionsAdded,
            achievementsImported: achievementsAdded,
            dailyStatsImported: statsAdded
        )
    }

    func resetAllData(modelContext: ModelContext) throws {
        try modelContext.delete(model: Session.self)
        try modelContext.delete(model: Achievement.self)
        try modelContext.delete(model: DailyStats.self)
        try modelContext.delete(model: Project.self)
        try modelContext.save()

        let resetKeys = [
            UserDefaultsKeys.currentXP,
            UserDefaultsKeys.currentLevel,
            UserDefaultsKeys.currentStreak,
            UserDefaultsKeys.lastStreakDate,
            UserDefaultsKeys.streakFreezesRemaining,
            UserDefaultsKeys.lastFreezeResetWeek,
            UserDefaultsKeys.hasUsedStreakFreeze,
            UserDefaultsKeys.selectedProjectId,
            UserDefaultsKeys.quickTaskTitle,
            UserDefaultsKeys.quickTaskTag,
        ]
        for key in resetKeys {
            defaults.removeObject(forKey: key)
        }
    }

    private func exportPreferences() -> [String: String] {
        let keys = [
            UserDefaultsKeys.pomodoroDuration,
            UserDefaultsKeys.shortBreakDuration,
            UserDefaultsKeys.longBreakDuration,
            UserDefaultsKeys.sessionsUntilLongBreak,
            UserDefaultsKeys.dailyGoal,
            UserDefaultsKeys.currentXP,
            UserDefaultsKeys.currentLevel,
            UserDefaultsKeys.currentStreak,
        ]
        var prefs = [String: String]()
        for key in keys {
            if let val = defaults.object(forKey: key) {
                prefs[key] = "\(val)"
            }
        }
        return prefs
    }
}

struct ExportData: Codable {
    let exportDate: String
    let sessions: [SessionExport]
    let achievements: [AchievementExport]
    let dailyStats: [DailyStatsExport]
    let projects: [ProjectExport]?
    let preferences: [String: String]

    init(
        exportDate: String,
        sessions: [SessionExport],
        achievements: [AchievementExport],
        dailyStats: [DailyStatsExport],
        projects: [ProjectExport]? = nil,
        preferences: [String: String]
    ) {
        self.exportDate = exportDate
        self.sessions = sessions
        self.achievements = achievements
        self.dailyStats = dailyStats
        self.projects = projects
        self.preferences = preferences
    }
}

struct ProjectExport: Codable {
    let id: String
    let name: String
    let colorHex: String
    let symbolName: String
    let weeklyGoalMinutes: Int
    let isArchived: Bool
    let createdAt: String

    init(project: Project) {
        self.id = project.id.uuidString
        self.name = project.name
        self.colorHex = project.colorHex
        self.symbolName = project.symbolName
        self.weeklyGoalMinutes = project.weeklyGoalMinutes
        self.isArchived = project.isArchived
        self.createdAt = ISO8601DateFormatter().string(from: project.createdAt)
    }
}

struct SessionExport: Codable {
    let id: String
    let startTime: String
    let endTime: String?
    let duration: Int
    let type: String
    let completed: Bool
    let reminderTitle: String?
    let xpEarned: Int
    let taskTitle: String?
    let tag: String?
    let notes: String?
    let overtimeSeconds: Int?
    let projectId: String?
    let projectName: String?

    init(session: Session) {
        let fmt = ISO8601DateFormatter()
        self.id = session.id.uuidString
        self.startTime = fmt.string(from: session.startTime)
        self.endTime = session.endTime.map { fmt.string(from: $0) }
        self.duration = session.duration
        self.type = session.type
        self.completed = session.completed
        self.reminderTitle = session.reminderTitle
        self.xpEarned = session.xpEarned
        self.taskTitle = session.taskTitle
        self.tag = session.tag
        self.notes = session.notes
        self.overtimeSeconds = session.overtimeSeconds
        self.projectId = session.projectId?.uuidString
        self.projectName = session.projectName
    }
}

struct AchievementExport: Codable {
    let type: String
    let unlockedAt: String

    init(achievement: Achievement) {
        self.type = achievement.type
        self.unlockedAt = ISO8601DateFormatter().string(from: achievement.unlockedAt)
    }
}

struct DailyStatsExport: Codable {
    let date: String
    let pomodorosCompleted: Int
    let totalFocusMinutes: Int
    let streakMaintained: Bool?
    let xpEarned: Int

    init(stats: DailyStats) {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        self.date = fmt.string(from: stats.date)
        self.pomodorosCompleted = stats.pomodorosCompleted
        self.totalFocusMinutes = stats.totalFocusMinutes
        self.streakMaintained = stats.streakMaintained
        self.xpEarned = stats.xpEarned
    }
}
