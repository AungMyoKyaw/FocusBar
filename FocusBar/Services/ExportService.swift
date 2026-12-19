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

    private static let csvFormulaScalars = CharacterSet(charactersIn: "=+-@\t\r\n")
    private static let csvQuoteScalars = CharacterSet(charactersIn: ",\"\r\n")

    private func csvEscape(_ value: String) -> String {
        let neutralized: String
        if let first = value.unicodeScalars.first, Self.csvFormulaScalars.contains(first) {
            neutralized = "'" + value
        } else {
            neutralized = value
        }
        if neutralized.rangeOfCharacter(from: Self.csvQuoteScalars) != nil {
            return "\"" + neutralized.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return neutralized
    }

    private func markdownTableEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "|", with: "/")
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "`", with: "'")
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
                lines.append("| \(markdownTableEscape(name)) | \(mins) min |")
            }
            lines.append("")
        }

        if !completedPomodoros.isEmpty {
            lines.append("## Recent Sessions")
            lines.append("")
            lines.append("| Date | Task | Project | Duration |")
            lines.append("| :--- | :--- | :--- | ---: |")
            for session in completedPomodoros.sorted(by: { $0.startTime > $1.startTime }).prefix(50) {
                let task = markdownTableEscape(session.displayTaskTitle)
                let proj = markdownTableEscape(session.projectName ?? "—")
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

        let maxImportBytes = 50 * 1024 * 1024
        if let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
           fileSize > maxImportBytes {
            throw AppError.dataError("Backup file exceeds the 50 MB import limit.")
        }

        let data = try Data(contentsOf: url)
        guard data.count <= maxImportBytes else {
            throw AppError.dataError("Backup file exceeds the 50 MB import limit.")
        }
        let exportData = try decodeExportData(data)
        return try applyImport(exportData, modelContext: modelContext)
    }

    func applyImport(_ exportData: ExportData, modelContext: ModelContext) throws -> ImportSummary {
        let iso = ISO8601DateFormatter()
        let dayFmt = DailyStatsExport.dayFormatter

        let existingSessions = try modelContext.fetch(FetchDescriptor<Session>())
        var existingIDs = Set(existingSessions.map(\.id))

        let existingAchievements = try modelContext.fetch(FetchDescriptor<Achievement>())
        var existingAchievementTypes = Set(existingAchievements.map(\.type))

        let existingStats = try modelContext.fetch(FetchDescriptor<DailyStats>())
        var existingStatDays = Set(existingStats.map { dayFmt.string(from: $0.date) })

        let existingProjects = try modelContext.fetch(FetchDescriptor<Project>())
        var existingProjectIDs = Set(existingProjects.map(\.id))

        for item in exportData.projects ?? [] {
            guard let parsedID = UUID(uuidString: item.id), !existingProjectIDs.contains(parsedID) else { continue }
            let createdAt = iso.date(from: item.createdAt) ?? Date()
            let project = Project(
                id: parsedID,
                name: String(item.name.prefix(120)),
                colorHex: String(item.colorHex.prefix(16)),
                symbolName: String(item.symbolName.prefix(64)),
                weeklyGoalMinutes: min(max(item.weeklyGoalMinutes, 1), 10_080),
                isArchived: item.isArchived,
                createdAt: createdAt
            )
            modelContext.insert(project)
            existingProjectIDs.insert(parsedID)
        }

        var sessionsAdded = 0
        for item in exportData.sessions {
            let parsedID = UUID(uuidString: item.id) ?? UUID()
            guard !existingIDs.contains(parsedID) else { continue }
            let start = iso.date(from: item.startTime) ?? Date()
            let sessionType = SessionType(rawValue: item.type) ?? .pomodoro
            let session = Session(
                startTime: start,
                duration: min(max(item.duration, 0), 86_400),
                type: sessionType,
                completed: item.completed,
                reminderId: nil,
                reminderTitle: item.reminderTitle.map { String($0.prefix(200)) },
                xpEarned: min(max(item.xpEarned, 0), 100_000),
                taskTitle: item.taskTitle.map { String($0.prefix(200)) },
                tag: item.tag.map { String($0.prefix(64)) },
                notes: item.notes.map { String($0.prefix(2_000)) },
                overtimeSeconds: min(max(item.overtimeSeconds ?? 0, 0), 86_400),
                projectId: item.projectId.flatMap(UUID.init(uuidString:)),
                projectName: item.projectName.map { String($0.prefix(120)) }
            )
            session.id = parsedID
            session.endTime = item.endTime.flatMap { iso.date(from: $0) }
            modelContext.insert(session)
            existingIDs.insert(parsedID)
            sessionsAdded += 1
        }

        let validAchievementIDs = Set(Constants.achievements.map(\.id))
        var achievementsAdded = 0
        for item in exportData.achievements {
            guard validAchievementIDs.contains(item.type),
                  !existingAchievementTypes.contains(item.type) else { continue }
            let unlocked = iso.date(from: item.unlockedAt) ?? Date()
            let achievement = Achievement(type: item.type, unlockedAt: unlocked)
            modelContext.insert(achievement)
            existingAchievementTypes.insert(item.type)
            achievementsAdded += 1
        }

        var statsAdded = 0
        for item in exportData.dailyStats {
            guard !existingStatDays.contains(item.date) else { continue }
            let date = dayFmt.date(from: item.date) ?? Date()
            let completed = min(max(item.pomodorosCompleted, 0), 200)
            let stats = DailyStats(
                date: date,
                pomodorosCompleted: completed,
                totalFocusMinutes: min(max(item.totalFocusMinutes, 0), 1_440),
                streakMaintained: item.streakMaintained ?? (completed > 0),
                xpEarned: min(max(item.xpEarned, 0), 1_000_000)
            )
            modelContext.insert(stats)
            existingStatDays.insert(item.date)
            statsAdded += 1
        }

        try modelContext.save()

        let boundedIntKeys: [(String, ClosedRange<Int>)] = [
            (UserDefaultsKeys.pomodoroDuration, 1...180),
            (UserDefaultsKeys.shortBreakDuration, 1...120),
            (UserDefaultsKeys.longBreakDuration, 1...180),
            (UserDefaultsKeys.sessionsUntilLongBreak, 1...24),
            (UserDefaultsKeys.dailyGoal, 1...50),
            (UserDefaultsKeys.currentXP, 0...10_000_000),
            (UserDefaultsKeys.currentLevel, 1...30),
            (UserDefaultsKeys.currentStreak, 0...10_000),
        ]
        for (key, range) in boundedIntKeys {
            if let str = exportData.preferences[key], let val = Int(str) {
                let clamped = min(max(val, range.lowerBound), range.upperBound)
                defaults.set(clamped, forKey: key)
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
    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    let date: String
    let pomodorosCompleted: Int
    let totalFocusMinutes: Int
    let streakMaintained: Bool?
    let xpEarned: Int

    init(stats: DailyStats) {
        self.date = Self.dayFormatter.string(from: stats.date)
        self.pomodorosCompleted = stats.pomodorosCompleted
        self.totalFocusMinutes = stats.totalFocusMinutes
        self.streakMaintained = stats.streakMaintained
        self.xpEarned = stats.xpEarned
    }
}
