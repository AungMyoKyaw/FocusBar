import SwiftUI
import SwiftData
import AppKit

@MainActor
final class FocusBarAppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: FocusBarAppDelegate?

    private var sharedModelContainer: ModelContainer!
    private var timerViewModel: TimerViewModel!
    private var statusBarController: StatusBarController?
    private var managedWindows: [String: NSWindow] = [:]
    private var activeDefaults: UserDefaults = .standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        let isUITesting = args.contains("--uitesting")
        let isRunningTests = isUITesting
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
        if !isRunningTests, let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if let existing = others.first {
                existing.activate()
                NSApp.terminate(nil)
                return
            }
        }
        Self.shared = self

        let defaults: UserDefaults
        if isUITesting {
            let suiteName = "aungmyokyaw.com.FocusBar.UITests"
            if args.contains("--reset-state") {
                UserDefaults.standard.removePersistentDomain(forName: suiteName)
            }
            defaults = UserDefaults(suiteName: suiteName) ?? .standard
        } else {
            defaults = .standard
        }
        self.activeDefaults = defaults

        defaults.register(defaults: [
            UserDefaultsKeys.pomodoroDuration: Constants.defaultPomodoroDuration,
            UserDefaultsKeys.shortBreakDuration: Constants.defaultShortBreakDuration,
            UserDefaultsKeys.longBreakDuration: Constants.defaultLongBreakDuration,
            UserDefaultsKeys.sessionsUntilLongBreak: Constants.defaultSessionsUntilLongBreak,
            UserDefaultsKeys.dailyGoal: Constants.defaultDailyGoal,
            UserDefaultsKeys.bannerEnabled: true,
            UserDefaultsKeys.soundEnabled: true,
            UserDefaultsKeys.focusEndSound: ChimeSound.glass.rawValue,
            UserDefaultsKeys.breakEndSound: ChimeSound.ping.rawValue,
            UserDefaultsKeys.soundVolume: 0.75,
            UserDefaultsKeys.ambientSoundMode: AmbientSoundMode.off.rawValue,
            UserDefaultsKeys.ambientVolume: 0.35,
            UserDefaultsKeys.autoStartNextSession: false,
            UserDefaultsKeys.autoStartBreaks: true,
            UserDefaultsKeys.autoStartFocus: true,
            UserDefaultsKeys.overtimeEnabled: false,
            UserDefaultsKeys.breakOverlayEnabled: true,
            UserDefaultsKeys.breakOverlayStrictness: BreakOverlayStrictness.friction.rawValue,
            UserDefaultsKeys.breakOverlayWarningSeconds: 10,
            UserDefaultsKeys.breakOverlaySuppressInCalls: true,
            UserDefaultsKeys.globalHotkeysEnabled: true,
            UserDefaultsKeys.calendarSyncEnabled: false,
            UserDefaultsKeys.calendarName: Constants.defaultCalendarName,
            UserDefaultsKeys.idleDetectionEnabled: false,
            UserDefaultsKeys.idleThresholdMinutes: Constants.defaultIdleThresholdMinutes,
            UserDefaultsKeys.distractionGuardEnabled: false,
            UserDefaultsKeys.distractionGuardMode: DistractionGuardMode.shield.rawValue,
            UserDefaultsKeys.blockedBundleIDs: "",
            UserDefaultsKeys.showEndTimeInMenuBar: false,
            UserDefaultsKeys.menuBarDisplayMode: MenuBarDisplayMode.timerText.rawValue,
            UserDefaultsKeys.mediaAutoPauseEnabled: false,
            UserDefaultsKeys.calendarMeetingGuardEnabled: true,
            UserDefaultsKeys.breakBreathingGuideEnabled: true,
        ])

        if !defaults.bool(forKey: UserDefaultsKeys.breakOverlayV2Migrated) {
            defaults.set(true, forKey: UserDefaultsKeys.breakOverlayEnabled)
            defaults.set(true, forKey: UserDefaultsKeys.breakOverlayV2Migrated)
        }
        if isUITesting && args.contains("--skip-onboarding") {
            defaults.set(true, forKey: UserDefaultsKeys.hasCompletedOnboarding)
        }

        let container = FocusBarModelContainerFactory.makeContainer(defaults: defaults, inMemoryOnly: isUITesting)
        self.sharedModelContainer = container

        let vm = TimerViewModel(
            timerService: TimerService(defaults: defaults),
            notificationService: NotificationService(defaults: defaults),
            gamificationViewModel: GamificationViewModel(defaults: defaults),
            hotkeyService: GlobalHotkeyService(defaults: defaults),
            defaults: defaults
        )
        vm.modelContext = container.mainContext
        vm.onLaunch(registerHotkeys: !isUITesting)
        FocusBarCommandBridge.shared.timerViewModel = vm
        self.timerViewModel = vm

        self.statusBarController = StatusBarController(
            timerViewModel: vm,
            modelContainer: container,
            defaults: defaults,
            onOpenWindow: { [weak self] id in
                self?.openWindow(id: id)
            }
        )

        if let openArg = args.first(where: { $0.hasPrefix("--open-window=") }) {
            let target = String(openArg.dropFirst("--open-window=".count))
            DispatchQueue.main.async { [weak self] in
                self?.openWindow(id: target)
            }
        } else if !defaults.bool(forKey: UserDefaultsKeys.hasCompletedOnboarding) {
            openWindow(id: "onboarding")
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleURL(url)
        }
    }

    func openWindow(id: String) {
        statusBarController?.closePopover()

        if let existing = managedWindows[id] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window: NSWindow
        switch id {
        case "onboarding":
            let controller = NSHostingController(
                rootView: OnboardingContainerView(defaults: activeDefaults, onDismiss: { [weak self] in
                    self?.managedWindows["onboarding"]?.makeFirstResponder(nil)
                    self?.managedWindows["onboarding"]?.close()
                })
            )
            controller.preferredContentSize = NSSize(width: 480, height: 560)
            window = NSWindow(contentViewController: controller)
            window.title = "Welcome to FocusBar"
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: 480, height: 560))

        case "settings":
            let controller = NSHostingController(
                rootView: SettingsView(timerViewModel: timerViewModel, defaults: activeDefaults)
                    .modelContainer(sharedModelContainer)
            )
            window = NSWindow(contentViewController: controller)
            window.title = "Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 580, height: 640))

        case "stats":
            let controller = NSHostingController(
                rootView: StatsView(defaults: activeDefaults)
                    .modelContainer(sharedModelContainer)
            )
            controller.preferredContentSize = NSSize(width: 760, height: 640)
            window = NSWindow(contentViewController: controller)
            window.title = "Statistics"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 760, height: 640))

        case "achievements":
            let controller = NSHostingController(
                rootView: AchievementsView()
                    .modelContainer(sharedModelContainer)
            )
            controller.preferredContentSize = NSSize(width: 660, height: 580)
            window = NSWindow(contentViewController: controller)
            window.title = "Achievements"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 660, height: 580))

        case "popover":
            let controller = NSHostingController(
                rootView: MenuBarView(timerViewModel: timerViewModel, onOpenWindow: { [weak self] id in
                    self?.openWindow(id: id)
                })
                .modelContainer(sharedModelContainer)
            )
            window = NSWindow(contentViewController: controller)
            window.title = "FocusBar"
            window.styleMask = [.titled, .closable]

        default:
            return
        }

        window.center()
        window.isReleasedWhenClosed = false
        managedWindows[id] = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func handleURL(_ url: URL, timerViewModel overrideVM: TimerViewModel? = nil) {
        let targetVM = overrideVM ?? timerViewModel
        guard let targetVM, url.scheme?.lowercased() == "focusbar" else { return }
        let rawHost = url.host?.isEmpty == false ? url.host : nil
        let trimmedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let action = (rawHost ?? trimmedPath).lowercased()
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        switch action {
        case "start":
            guard targetVM.timerState != .running else { return }
            if let task = queryItems.first(where: { $0.name == "task" })?.value {
                let sanitized = String(task.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
                if !sanitized.isEmpty {
                    targetVM.quickTaskTitle = sanitized
                }
            }
            if let minsStr = queryItems.first(where: { $0.name == "minutes" })?.value,
               let mins = Int(minsStr) {
                let clamped = min(max(mins, 1), 180)
                targetVM.selectSessionType(.pomodoro)
                targetVM.startFocus(duration: clamped)
            } else {
                targetVM.startFocus()
            }
        case "pause":
            targetVM.pause()
        case "toggle":
            targetVM.togglePauseResume()
        case "skip":
            targetVM.skip()
        case "reset":
            targetVM.reset()
        default:
            break
        }
    }
}

@main
struct FocusBarApp: App {
    @NSApplicationDelegateAdaptor(FocusBarAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsRedirectView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    FocusBarAppDelegate.shared?.openWindow(id: "settings")
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

private struct SettingsRedirectView: View {
    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .onAppear {
                NSApp.windows
                    .first(where: { $0.identifier?.rawValue.contains("Settings") == true })?
                    .close()
                FocusBarAppDelegate.shared?.openWindow(id: "settings")
            }
    }
}
