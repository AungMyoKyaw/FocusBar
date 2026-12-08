import Foundation
import AppKit

@MainActor
final class ShortcutAutomationService {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func triggerFocusStarted() {
        runShortcutIfConfigured(forKey: UserDefaultsKeys.shortcutOnFocusStart)
    }

    func triggerBreakStarted() {
        runShortcutIfConfigured(forKey: UserDefaultsKeys.shortcutOnBreakStart)
    }

    func triggerSessionCompleted() {
        runShortcutIfConfigured(forKey: UserDefaultsKeys.shortcutOnSessionComplete)
    }

    func runShortcut(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: name)]
        guard let url = components.url else { return }
        NSWorkspace.shared.open(url)
        LoggingService.logInfo("Triggered Apple Shortcut '\(name)'", category: .timer)
    }

    private func runShortcutIfConfigured(forKey key: String) {
        guard let name = defaults.string(forKey: key),
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        runShortcut(named: name)
    }
}
