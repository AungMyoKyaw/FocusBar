import Foundation
import SwiftData
import SwiftUI

@Model
final class Project {
    var id: UUID = UUID()
    var name: String = ""
    var colorHex: String = "#E8412C"
    var symbolName: String = "folder.fill"
    var weeklyGoalMinutes: Int = 300
    var isArchived: Bool = false
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: String = "#E8412C",
        symbolName: String = "folder.fill",
        weeklyGoalMinutes: Int = 300,
        isArchived: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.symbolName = symbolName
        self.weeklyGoalMinutes = weeklyGoalMinutes
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    @MainActor
    var color: Color {
        Color(hex: colorHex) ?? FocusBarTheme.focusAccent
    }
}

extension Color {
    nonisolated init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
