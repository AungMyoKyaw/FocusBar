import Foundation

struct WidgetTimerSnapshot: Codable, Equatable, Sendable {
    let state: String
    let sessionType: String
    let formattedTime: String
    let progress: Double
    let dailyCompleted: Int
    let dailyGoal: Int
    let currentStreak: Int
    let activeTask: String?
    let activeProject: String?
    let updatedAt: Date
}

@MainActor
final class WidgetSnapshotService {
    static let snapshotKey = "focusBar.widget.latestSnapshot"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    convenience init(appGroupIdentifier: String) {
        if appGroupIdentifier == FocusBarModelContainerFactory.appGroupIdentifier {
            self.init(defaults: .standard)
        } else {
            self.init(defaults: UserDefaults(suiteName: appGroupIdentifier) ?? .standard)
        }
    }

    func publish(_ snapshot: WidgetTimerSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: Self.snapshotKey)
    }

    static func loadLatest(from defaults: UserDefaults? = .standard) -> WidgetTimerSnapshot? {
        let target = defaults ?? .standard
        guard let data = target.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetTimerSnapshot.self, from: data)
    }
}
