import Foundation
import SwiftData

@Model
final class Session {
    var id: UUID = UUID()
    var startTime: Date = Date()
    var endTime: Date? = nil
    var duration: Int = 0
    var type: String = SessionType.pomodoro.rawValue
    var completed: Bool = false
    var reminderId: String? = nil
    var reminderTitle: String? = nil
    var xpEarned: Int = 0
    var taskTitle: String? = nil
    var tag: String? = nil
    var notes: String? = nil
    var overtimeSeconds: Int = 0
    var projectId: UUID? = nil
    var projectName: String? = nil

    init(
        startTime: Date,
        duration: Int,
        type: SessionType,
        completed: Bool = false,
        reminderId: String? = nil,
        reminderTitle: String? = nil,
        xpEarned: Int = 0,
        taskTitle: String? = nil,
        tag: String? = nil,
        notes: String? = nil,
        overtimeSeconds: Int = 0,
        projectId: UUID? = nil,
        projectName: String? = nil
    ) {
        self.id = UUID()
        self.startTime = startTime
        self.duration = duration
        self.type = type.rawValue
        self.completed = completed
        self.reminderId = reminderId
        self.reminderTitle = reminderTitle
        self.xpEarned = xpEarned
        self.taskTitle = taskTitle
        self.tag = tag
        self.notes = notes
        self.overtimeSeconds = overtimeSeconds
        self.projectId = projectId
        self.projectName = projectName
    }

    var sessionType: SessionType {
        get { SessionType(rawValue: type) ?? .pomodoro }
        set { type = newValue.rawValue }
    }

    var displayTaskTitle: String {
        if let taskTitle, !taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return taskTitle
        }
        if let reminderTitle, !reminderTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return reminderTitle
        }
        if let projectName, !projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return projectName
        }
        if let tag, !tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "#\(tag)"
        }
        return "Unlinked"
    }
}
