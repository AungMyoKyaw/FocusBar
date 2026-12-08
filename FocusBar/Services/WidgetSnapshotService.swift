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

    private let sharedDefaults: UserDefaults?

    init(appGroupIdentifier: String = FocusBarModelContainerFactory.appGroupIdentifier) {
        self.sharedDefaults = UserDefaults(suiteName: appGroupIdentifier)
    }

    func publish(_ snapshot: WidgetTimerSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        sharedDefaults?.set(data, forKey: Self.snapshotKey)
        UserDefaults.standard.set(data, forKey: Self.snapshotKey)
    }

    static func loadLatest(from defaults: UserDefaults? = UserDefaults(suiteName: FocusBarModelContainerFactory.appGroupIdentifier)) -> WidgetTimerSnapshot? {
        let data = defaults?.data(forKey: snapshotKey) ?? UserDefaults.standard.data(forKey: snapshotKey)
        guard let data else { return nil }
        return try? JSONDecoder().decode(WidgetTimerSnapshot.self, from: data)
    }
}
