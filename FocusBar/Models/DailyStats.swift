import Foundation
import SwiftData

@Model
final class DailyStats {
    var id: UUID = UUID()
    var date: Date = Date()
    var pomodorosCompleted: Int = 0
    var totalFocusMinutes: Int = 0
    var streakMaintained: Bool = false
    var xpEarned: Int = 0

    init(
        date: Date,
        pomodorosCompleted: Int = 0,
        totalFocusMinutes: Int = 0,
        streakMaintained: Bool = false,
        xpEarned: Int = 0
    ) {
        self.id = UUID()
        self.date = Calendar.current.startOfDay(for: date)
        self.pomodorosCompleted = pomodorosCompleted
        self.totalFocusMinutes = totalFocusMinutes
        self.streakMaintained = streakMaintained
        self.xpEarned = xpEarned
    }
}
