import SwiftUI
import SwiftData
import AppKit

@MainActor
final class FocusBarAppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: FocusBarAppDelegate?

    private var sharedModelContainer: ModelContainer?
    private var timerViewModel: TimerViewModel?
    private var statusBarController: StatusBarController?
    private var managedWindows: [String: NSWindow] = [:]
    private var activeDefaults: UserDefaults = .standard
    private var isUnitTestHost = false
    private(set) var lastRequestedWindowID: String?
    let mainNavigationState = MainWindowNavigationState()
    nonisolated(unsafe) private var windowCloseObservers: [NSObjectProtocol] = []

    deinit {
        for observer in windowCloseObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    static func shouldOpenMainWindowOnLaunch(defaults: UserDefaults, arguments: [String] = []) -> Bool {
        if arguments.contains("--background") || arguments.contains("--silent") {
            return false
        }
        if let stored = defaults.object(forKey: UserDefaultsKeys.openMainWindowOnLaunch) as? Bool {
            return stored
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        let isUITesting = args.contains("--uitesting")
        let isRunningTests = isUITesting
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
        self.isUnitTestHost = isRunningTests && !isUITesting
        if !isRunningTests, let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if let existing = others.first {
                if let openURL = URL(string: "focusbar://open") {
                    NSWorkspace.shared.open(openURL)
                }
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
            UserDefaultsKeys.openMainWindowOnLaunch: true,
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
                self?.routeUserWindowRequest(id: id)
            }
        )

        openInitialWindowIfNeeded(args: args, defaults: defaults)
    }

    private func openInitialWindowIfNeeded(args: [String], defaults: UserDefaults) {
        if let openArg = args.first(where: { $0.hasPrefix("--open-window=") }) {
            let target = String(openArg.dropFirst("--open-window=".count))
            DispatchQueue.main.async { [weak self] in
                self?.openWindow(id: target)
            }
        } else if !isUnitTestHost {
            if !defaults.bool(forKey: UserDefaultsKeys.hasCompletedOnboarding) {
                openWindow(id: "onboarding")
            } else if Self.shouldOpenMainWindowOnLaunch(defaults: defaults, arguments: args) {
                openWindow(id: "main")
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let mainWindow = managedWindows["main"], mainWindow.isVisible {
            mainWindow.makeKeyAndOrderFront(nil)
            if !isUnitTestHost {
                NSApp.activate()
            }
        } else if let visibleWindow = managedWindows.values.first(where: { $0.isVisible }) {
            visibleWindow.makeKeyAndOrderFront(nil)
            if !isUnitTestHost {
                NSApp.activate()
            }
        } else {
            openWindow(id: "main")
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleURL(url)
        }
    }

    func routeUserWindowRequest(id: String) {
        switch id {
        case "stats":
            mainNavigationState.selectedSection = .statistics
            openWindow(id: "main")
        case "achievements":
            mainNavigationState.selectedSection = .achievements
            openWindow(id: "main")
        case "settings":
            mainNavigationState.selectedSection = .settings
            openWindow(id: "main")
        default:
            openWindow(id: id)
        }
    }

    func openWindow(id: String) {
        lastRequestedWindowID = id
        statusBarController?.closePopover()

        if let existing = managedWindows[id] {
            if !isUnitTestHost {
                NSApp.setActivationPolicy(.regular)
            }
            existing.makeKeyAndOrderFront(nil)
            if !isUnitTestHost {
                NSApp.activate()
            }
            return
        }

        guard let window = makeManagedWindow(id: id) else { return }
        window.center()
        window.isReleasedWhenClosed = false
        managedWindows[id] = window

        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            Task { @MainActor [weak self, weak window] in
                guard let self, !self.isUnitTestHost else { return }
                let hasOtherVisible = self.managedWindows.values.contains { $0 !== window && $0.isVisible }
                if !hasOtherVisible {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
        windowCloseObservers.append(observer)

        if !isUnitTestHost {
            NSApp.setActivationPolicy(.regular)
        }
        window.makeKeyAndOrderFront(nil)
        if !isUnitTestHost {
            NSApp.activate()
        }
    }

    private func makeManagedWindow(id: String) -> NSWindow? {
        switch id {
        case "onboarding":
            let controller = NSHostingController(
                rootView: OnboardingContainerView(defaults: activeDefaults, onDismiss: { [weak self] in
                    self?.managedWindows["onboarding"]?.makeFirstResponder(nil)
                    self?.managedWindows["onboarding"]?.close()
                    self?.openWindow(id: "main")
                })
            )
            controller.preferredContentSize = NSSize(width: 480, height: 560)
            let window = NSWindow(contentViewController: controller)
            window.title = "Welcome to FocusBar"
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: 480, height: 560))
            return window

        case "main":
            guard let timerViewModel, let sharedModelContainer else { return nil }
            let controller = NSHostingController(
                rootView: MainWindowView(
                    timerViewModel: timerViewModel,
                    defaults: activeDefaults,
                    navigationState: mainNavigationState
                )
                .modelContainer(sharedModelContainer)
            )
            let window = NSWindow(contentViewController: controller)
            window.title = "FocusBar"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.toolbarStyle = .unified
            window.minSize = NSSize(width: 990, height: 600)
            window.setContentSize(NSSize(width: 1080, height: 680))
            return window

        case "settings":
            guard let timerViewModel, let sharedModelContainer else { return nil }
            let controller = NSHostingController(
                rootView: SettingsView(timerViewModel: timerViewModel, defaults: activeDefaults)
                    .modelContainer(sharedModelContainer)
            )
            let window = NSWindow(contentViewController: controller)
            window.title = "Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.minSize = NSSize(width: 540, height: 520)
            window.setContentSize(NSSize(width: 580, height: 640))
            return window

        case "stats":
            guard let sharedModelContainer else { return nil }
            let controller = NSHostingController(
                rootView: StatsView(defaults: activeDefaults)
                    .modelContainer(sharedModelContainer)
            )
            controller.preferredContentSize = NSSize(width: 760, height: 640)
            let window = NSWindow(contentViewController: controller)
            window.title = "Statistics"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 760, height: 640))
            return window

        case "achievements":
            guard let sharedModelContainer else { return nil }
            let controller = NSHostingController(
                rootView: AchievementsView()
                    .modelContainer(sharedModelContainer)
            )
            controller.preferredContentSize = NSSize(width: 660, height: 580)
            let window = NSWindow(contentViewController: controller)
            window.title = "Achievements"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 660, height: 580))
            return window

        case "popover":
            guard let timerViewModel, let sharedModelContainer else { return nil }
            let controller = NSHostingController(
                rootView: MenuBarView(timerViewModel: timerViewModel, onOpenWindow: { [weak self] id in
                    self?.routeUserWindowRequest(id: id)
                })
                .modelContainer(sharedModelContainer)
            )
            let window = NSWindow(contentViewController: controller)
            window.title = "FocusBar"
            window.styleMask = [.titled, .closable]
            return window

        default:
            return nil
        }
    }

    func handleURL(_ url: URL, timerViewModel overrideVM: TimerViewModel? = nil) {
        guard url.scheme?.lowercased() == "focusbar" else { return }
        let rawHost = url.host?.isEmpty == false ? url.host : nil
        let trimmedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let action = (rawHost ?? trimmedPath).lowercased()

        if action == "open" || action == "main" {
            openWindow(id: "main")
            return
        }

        let targetVM = overrideVM ?? timerViewModel
        guard let targetVM else { return }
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
                if targetVM.timerState == .paused {
                    targetVM.stopCycle()
                }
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
            CommandGroup(after: .newItem) {
                Button("Open FocusBar Window") {
                    FocusBarAppDelegate.shared?.openWindow(id: "main")
                }
                .keyboardShortcut("0", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    FocusBarAppDelegate.shared?.routeUserWindowRequest(id: "settings")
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
                FocusBarAppDelegate.shared?.routeUserWindowRequest(id: "settings")
            }
    }
}
