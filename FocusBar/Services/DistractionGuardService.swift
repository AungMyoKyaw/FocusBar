import Foundation
import AppKit
import SwiftUI

struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    let bundleID: String
    let name: String
    let path: String

    var id: String { bundleID }
}

enum InstalledAppsProvider {
    static func loadApps() -> [InstalledAppInfo] {
        var seen = [String: InstalledAppInfo]()
        let fm = FileManager.default
        let searchDirs: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ]

        let selfBundleID = Bundle.main.bundleIdentifier?.lowercased() ?? ""

        for dir in searchDirs {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in items where url.pathExtension.lowercased() == "app" {
                guard let bundle = Bundle(url: url),
                      let bundleID = bundle.bundleIdentifier,
                      !bundleID.isEmpty,
                      bundleID.lowercased() != selfBundleID else { continue }
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let key = bundleID.lowercased()
                if seen[key] == nil {
                    seen[key] = InstalledAppInfo(bundleID: bundleID, name: name, path: url.path)
                }
            }
        }

        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty,
                  bundleID.lowercased() != selfBundleID else { continue }
            let key = bundleID.lowercased()
            if seen[key] == nil {
                let name = app.localizedName ?? bundleID
                let path = app.bundleURL?.path ?? ""
                seen[key] = InstalledAppInfo(bundleID: bundleID, name: name, path: path)
            }
        }

        return seen.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

@MainActor
final class DistractionGuardService {
    var onDistractingAppActivated: ((String) -> Void)?

    nonisolated(unsafe) private var observer: NSObjectProtocol?
    private(set) var isMonitoring = false
    private(set) var blockedBundleIDs: Set<String> = []
    private(set) var mode: DistractionGuardMode = .shield
    private var lastNudgeDates: [String: Date] = [:]
    private var snoozedUntil: [String: Date] = [:]
    private var shieldPanel: NSPanel?
    private var currentTaskTitle: String?

    func startMonitoring(
        blockedBundleIDs: [String],
        mode: DistractionGuardMode = .nudge,
        taskTitle: String? = nil
    ) {
        self.blockedBundleIDs = Set(blockedBundleIDs.map { $0.lowercased() })
        self.mode = mode
        self.currentTaskTitle = taskTitle

        guard !self.blockedBundleIDs.isEmpty else {
            stopMonitoring()
            return
        }
        guard !isMonitoring else { return }

        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                guard let self, let app else { return }
                self.handleActivatedApp(app)
            }
        }
        isMonitoring = true
    }

    func stopMonitoring() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observer = nil
        isMonitoring = false
        dismissShield()
    }

    func snooze(bundleID: String, duration: TimeInterval = 120) {
        snoozedUntil[bundleID.lowercased()] = Date().addingTimeInterval(duration)
        dismissShield()
    }

    func isSnoozed(bundleID: String, now: Date = Date()) -> Bool {
        guard let until = snoozedUntil[bundleID.lowercased()] else { return false }
        return now < until
    }

    func dismissShield() {
        shieldPanel?.close()
        shieldPanel = nil
    }

    private func handleActivatedApp(_ app: NSRunningApplication) {
        guard let rawBundleID = app.bundleIdentifier else { return }
        let bundleID = rawBundleID.lowercased()
        if let selfID = Bundle.main.bundleIdentifier?.lowercased(), bundleID == selfID {
            return
        }
        guard blockedBundleIDs.contains(bundleID) else { return }

        let now = Date()
        if isSnoozed(bundleID: bundleID, now: now) {
            return
        }

        let name = app.localizedName ?? rawBundleID

        switch mode {
        case .nudge:
            if let last = lastNudgeDates[bundleID], now.timeIntervalSince(last) < 60 {
                return
            }
            lastNudgeDates[bundleID] = now
            onDistractingAppActivated?(name)

        case .shield:
            presentShield(appName: name, bundleID: bundleID, runningApp: app)

        case .autoHide:
            app.hide()
            presentShield(appName: name, bundleID: bundleID, runningApp: app)
        }
    }

    private func presentShield(appName: String, bundleID: String, runningApp: NSRunningApplication) {
        dismissShield()

        let shieldView = FocusShieldCardView(
            appName: appName,
            taskTitle: currentTaskTitle,
            onReturnToFocus: { [weak self] in
                runningApp.hide()
                self?.dismissShield()
            },
            onAllowTwoMinutes: { [weak self] in
                self?.snooze(bundleID: bundleID, duration: 120)
                runningApp.unhide()
                runningApp.activate()
            }
        )

        let hosting = NSHostingController(rootView: shieldView)
        hosting.sizingOptions = []
        let size = NSSize(width: 380, height: 156)
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = NSPoint(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.midY - size.height / 2 + 80
        )

        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentViewController = hosting
        panel.orderFrontRegardless()
        shieldPanel = panel
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
}

private struct FocusShieldCardView: View {
    let appName: String
    let taskTitle: String?
    let onReturnToFocus: () -> Void
    let onAllowTwoMinutes: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FocusBarTheme.focusAccent)
                Text("Focus Guard")
                    .font(.headline)
                Spacer()
                Text(appName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }

            Text(
                (taskTitle?.isEmpty == false)
                    ? "Stay locked in on \"\(taskTitle!)\"."
                    : "You're currently in an active Focus session."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(2)

            HStack(spacing: 10) {
                Button("Allow 2m") {
                    onAllowTwoMinutes()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()

                Button("Return to Focus") {
                    onReturnToFocus()
                }
                .buttonStyle(.borderedProminent)
                .tint(FocusBarTheme.focusAccent)
                .controlSize(.regular)
            }
        }
        .padding(18)
        .frame(width: 380, height: 156)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }
}
