import AppKit
import Observation
import SwiftData
import SwiftUI

enum StatusBarLayoutMetrics {
    static let iconLength: CGFloat = 28
    static let progressBarLength: CGFloat = 66
    static let standardTimerLength: CGFloat = 68
    static let extendedTimerLength: CGFloat = 74
    static let standardEndTimeLength: CGFloat = 114
    static let extendedEndTimeLength: CGFloat = 122

    static func length(
        displayMode: MenuBarDisplayMode,
        isIdle: Bool,
        isOvertime: Bool,
        remainingSeconds: Int,
        showEndTime: Bool
    ) -> CGFloat {
        if isIdle || displayMode == .icon {
            return iconLength
        }
        switch displayMode {
        case .icon:
            return iconLength
        case .progressBar:
            return progressBarLength
        case .timerText:
            let needsExtraDigitWidth = isOvertime || remainingSeconds >= 6000
            if showEndTime {
                return needsExtraDigitWidth ? extendedEndTimeLength : standardEndTimeLength
            }
            return needsExtraDigitWidth ? extendedTimerLength : standardTimerLength
        }
    }
}

@MainActor
final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let timerViewModel: TimerViewModel
    private let defaults: UserDefaults
    private let onOpenWindow: (String) -> Void

    private let monospacedFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize(for: .regular),
        weight: .regular
    )
    private let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)

    private var hasRenderedOnce = false
    private var lastLength: CGFloat = -1
    private var lastTitle: String?
    private var lastImageKey: String?
    private var lastModeKey: String?
    private var lastObservedDisplayMode: MenuBarDisplayMode = .timerText
    private var lastObservedShowEndTime: Bool = false
    private var observationGeneration: Int = 0
    private var isDisplayAsleepOrLocked: Bool = false

    private weak var observedWindow: NSWindow?
    nonisolated(unsafe) private var occlusionObserver: NSObjectProtocol?
    nonisolated(unsafe) private var defaultsObserver: NSObjectProtocol?
    nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []

    init(
        timerViewModel: TimerViewModel,
        modelContainer: ModelContainer,
        defaults: UserDefaults = .standard,
        onOpenWindow: @escaping (String) -> Void
    ) {
        self.timerViewModel = timerViewModel
        self.defaults = defaults
        self.onOpenWindow = onOpenWindow
        self.statusItem = NSStatusBar.system.statusItem(withLength: StatusBarLayoutMetrics.iconLength)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let rootView = MenuBarView(timerViewModel: timerViewModel, onOpenWindow: onOpenWindow)
            .modelContainer(modelContainer)
        popover.contentViewController = NSHostingController(rootView: rootView)
        self.popover = popover

        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
        }

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: defaults,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleDefaultsChange()
            }
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        let sleepNames: [NSNotification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification
        ]
        for name in sleepNames {
            let token = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isDisplayAsleepOrLocked = true
                }
            }
            workspaceObservers.append(token)
        }
        let wakeNames: [NSNotification.Name] = [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        for name in wakeNames {
            let token = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isDisplayAsleepOrLocked = false
                    self.render(force: true)
                }
            }
            workspaceObservers.append(token)
        }

        lastObservedDisplayMode = currentDisplayMode()
        lastObservedShowEndTime = defaults.bool(forKey: UserDefaultsKeys.showEndTimeInMenuBar)
        render(force: true)
        startObservationTracking()
    }

    deinit {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
        for token in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    func closePopover() {
        if popover.isShown {
            popover.contentViewController?.view.window?.makeFirstResponder(nil)
            popover.performClose(nil)
        }
        popover.behavior = .transient
    }

    func openPopover(keepOpen: Bool = false) {
        guard let button = statusItem.button else { return }
        if keepOpen {
            popover.behavior = .applicationDefined
        }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate()
        }
    }

    @objc private func handleStatusItemClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
        if isRightClick {
            closePopover()
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.contentViewController?.view.window?.makeFirstResponder(nil)
            popover.performClose(sender)
            popover.behavior = .transient
        } else {
            popover.behavior = .transient
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        if timerViewModel.isOvertime {
            menu.addItem(makeMenuItem("Finish & Log", action: #selector(menuFinishOvertime)))
            menu.addItem(makeMenuItem("Stop Cycle", action: #selector(menuStopCycle)))
        } else if timerViewModel.timerState == .idle {
            menu.addItem(makeMenuItem("Start \(timerViewModel.currentSessionType.displayName)", action: #selector(menuStartOrToggle)))
            if timerViewModel.breakOverlayController.isTransitionCountdownActive {
                menu.addItem(makeMenuItem("Stop Cycle", action: #selector(menuStopCycle)))
            }
        } else {
            let toggleTitle = timerViewModel.timerState == .running ? "Pause" : "Resume"
            menu.addItem(makeMenuItem(toggleTitle, action: #selector(menuStartOrToggle)))
            menu.addItem(makeMenuItem("Extend +5m", action: #selector(menuExtendFive)))
            menu.addItem(makeMenuItem("Skip Session", action: #selector(menuSkip)))
            menu.addItem(makeMenuItem("Stop Cycle", action: #selector(menuStopCycle)))
        }

        menu.addItem(.separator())

        let ambientMenu = NSMenu()
        for mode in AmbientSoundMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(menuSelectAmbient(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = timerViewModel.ambientSoundMode == mode ? .on : .off
            ambientMenu.addItem(item)
        }
        let ambientRoot = NSMenuItem(title: "Ambient Sound", action: nil, keyEquivalent: "")
        ambientRoot.submenu = ambientMenu
        menu.addItem(ambientRoot)

        let floatTitle = timerViewModel.isFloatingTimerVisible ? "Hide Floating Widget" : "Show Floating Widget"
        menu.addItem(makeMenuItem(floatTitle, action: #selector(menuToggleFloating)))

        menu.addItem(.separator())
        menu.addItem(makeMenuItem("Open FocusBar...", action: #selector(menuOpenMain), keyEquivalent: "0"))
        menu.addItem(makeMenuItem("Statistics...", action: #selector(menuOpenStats)))
        menu.addItem(makeMenuItem("Achievements...", action: #selector(menuOpenAchievements)))
        menu.addItem(makeMenuItem("Settings...", action: #selector(menuOpenSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem("Quit FocusBar", action: #selector(menuQuit), keyEquivalent: "q"))

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makeMenuItem(_ title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    @objc private func menuStartOrToggle() { timerViewModel.togglePauseResume() }
    @objc private func menuFinishOvertime() { timerViewModel.completeOvertimeSession() }
    @objc private func menuExtendFive() { timerViewModel.extendActiveSession(by: 5) }
    @objc private func menuSkip() { timerViewModel.skip() }
    @objc private func menuStopCycle() { timerViewModel.stopCycle() }
    @objc private func menuToggleFloating() { timerViewModel.toggleFloatingTimer() }
    @objc private func menuOpenMain() { onOpenWindow("main") }
    @objc private func menuOpenStats() { onOpenWindow("stats") }
    @objc private func menuOpenAchievements() { onOpenWindow("achievements") }
    @objc private func menuOpenSettings() { onOpenWindow("settings") }
    @objc private func menuQuit() { NSApplication.shared.terminate(nil) }
    @objc private func menuSelectAmbient(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = AmbientSoundMode(rawValue: raw) {
            timerViewModel.ambientSoundMode = mode
        }
    }

    private func currentDisplayMode() -> MenuBarDisplayMode {
        let raw = defaults.string(forKey: UserDefaultsKeys.menuBarDisplayMode) ?? MenuBarDisplayMode.timerText.rawValue
        return MenuBarDisplayMode(rawValue: raw) ?? .timerText
    }

    private func startObservationTracking() {
        observationGeneration += 1
        let generation = observationGeneration
        let mode = currentDisplayMode()

        withObservationTracking {
            _ = timerViewModel.timerState
            _ = timerViewModel.currentSessionType
            _ = timerViewModel.isOvertime
            switch mode {
            case .icon:
                break
            case .progressBar:
                _ = timerViewModel.sessionProgress
            case .timerText:
                _ = timerViewModel.remainingSeconds
                _ = timerViewModel.overtimeSeconds
            }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.observationGeneration == generation else { return }
                self.render(force: false)
                self.startObservationTracking()
            }
        }
    }

    private func handleDefaultsChange() {
        let mode = currentDisplayMode()
        let showEndTime = defaults.bool(forKey: UserDefaultsKeys.showEndTimeInMenuBar)
        guard mode != lastObservedDisplayMode || showEndTime != lastObservedShowEndTime else {
            return
        }
        lastObservedDisplayMode = mode
        lastObservedShowEndTime = showEndTime
        render(force: true)
        startObservationTracking()
    }

    private func attachOcclusionObserverIfNeeded(for button: NSStatusBarButton) {
        guard let window = button.window, window !== observedWindow else { return }
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
            self.occlusionObserver = nil
        }
        observedWindow = window
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let currentWindow = self.statusItem.button?.window else { return }
                if currentWindow.occlusionState.contains(.visible) {
                    self.render(force: true)
                }
            }
        }
    }

    private func render(force: Bool) {
        guard let button = statusItem.button else { return }
        attachOcclusionObserverIfNeeded(for: button)

        let displayMode = currentDisplayMode()
        let showEndTime = defaults.bool(forKey: UserDefaultsKeys.showEndTimeInMenuBar)
        let isIdle = timerViewModel.timerState == .idle
        let targetLength = StatusBarLayoutMetrics.length(
            displayMode: displayMode,
            isIdle: isIdle,
            isOvertime: timerViewModel.isOvertime,
            remainingSeconds: timerViewModel.remainingSeconds,
            showEndTime: showEndTime
        )
        let modeKey = "\(displayMode.rawValue)|\(showEndTime)|\(isIdle)"

        // When the display is asleep/locked or the status item is occluded (e.g. crowded menu bar / behind notch),
        // skip 1Hz tick mutations so macOS never oscillates menu bar layout or invalidates torn-down snapshot scenes.
        if !force && isDisplayAsleepOrLocked {
            return
        }
        if !force,
           hasRenderedOnce,
           modeKey == lastModeKey,
           targetLength == lastLength,
           let window = button.window {
            let occluded = !window.isVisible || !window.occlusionState.contains(.visible)
            if occluded {
                return
            }
        }

        if statusItem.length != targetLength {
            statusItem.length = targetLength
        }
        lastLength = targetLength
        lastModeKey = modeKey

        let symbolName = timerViewModel.menuBarSystemImage
        let newTitle: String
        let imageKey: String

        if isIdle || displayMode == .icon {
            newTitle = ""
            imageKey = "symbol:\(symbolName)"
        } else if displayMode == .progressBar {
            let bucket = Int((timerViewModel.sessionProgress * 34.0).rounded())
            newTitle = ""
            imageKey = "progress:\(symbolName):\(bucket)"
        } else {
            newTitle = timerViewModel.menuBarTitle
            imageKey = "symbol:\(symbolName)"
        }

        if imageKey != lastImageKey {
            if displayMode == .progressBar, !isIdle {
                let bucket = Int((timerViewModel.sessionProgress * 34.0).rounded())
                button.image = renderProgressImage(symbolName: symbolName, filledPixels: bucket)
            } else {
                let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                    .withSymbolConfiguration(symbolConfig)
                image?.isTemplate = true
                button.image = image
            }
            lastImageKey = imageKey
        }

        if newTitle != lastTitle {
            if newTitle.isEmpty {
                button.attributedTitle = NSAttributedString(string: "")
                if button.imagePosition != .imageOnly {
                    button.imagePosition = .imageOnly
                }
            } else {
                button.attributedTitle = NSAttributedString(
                    string: newTitle,
                    attributes: [.font: monospacedFont]
                )
                if button.imagePosition != .imageLeading {
                    button.imagePosition = .imageLeading
                }
            }
            lastTitle = newTitle
        }

        hasRenderedOnce = true
    }

    private func renderProgressImage(symbolName: String, filledPixels: Int) -> NSImage {
        Self.makeProgressImage(
            symbolName: symbolName,
            symbolConfig: symbolConfig,
            filledPixels: filledPixels
        )
    }

    nonisolated static func makeProgressImage(
        symbolName: String,
        symbolConfig: NSImage.SymbolConfiguration,
        filledPixels: Int
    ) -> NSImage {
        let size = NSSize(width: 54, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(symbolConfig) {
                let symbolSize = symbol.size
                let y = (size.height - symbolSize.height) / 2.0
                symbol.draw(in: NSRect(x: 0, y: y, width: symbolSize.width, height: symbolSize.height))
            }

            let trackRect = NSRect(x: 18, y: 6.5, width: 34, height: 5)
            let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: 2.5, yRadius: 2.5)
            NSColor.labelColor.withAlphaComponent(0.28).setFill()
            trackPath.fill()

            let clampedWidth = max(4, min(34, CGFloat(filledPixels)))
            if filledPixels > 0 {
                let fillRect = NSRect(x: 18, y: 6.5, width: clampedWidth, height: 5)
                let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 2.5, yRadius: 2.5)
                NSColor.labelColor.setFill()
                fillPath.fill()
            }

            return true
        }
        image.isTemplate = true
        return image
    }
}
