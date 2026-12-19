import SwiftUI

struct SettingsIntegrationsTab: View {
    @Binding var viewModel: SettingsViewModel
    let timerViewModel: TimerViewModel?
    @Binding var showingAppPicker: Bool

    private var parsedBlockedBundleIDs: [String] {
        viewModel.blockedBundleIDs
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        Form {
            Section("Global Keyboard Shortcuts") {
                Toggle("Enable Global Hotkeys", isOn: $viewModel.globalHotkeysEnabled)
                    .onChange(of: viewModel.globalHotkeysEnabled) { _, _ in
                        timerViewModel?.refreshHotkeysFromDefaults()
                    }
                if viewModel.globalHotkeysEnabled {
                    HotkeyRecorderRow(title: "Start / Pause", binding: $viewModel.hotkeyStartPause) {
                        timerViewModel?.refreshHotkeysFromDefaults()
                    }
                    HotkeyRecorderRow(title: "Reset Timer", binding: $viewModel.hotkeyReset) {
                        timerViewModel?.refreshHotkeysFromDefaults()
                    }
                    HotkeyRecorderRow(title: "Skip Session", binding: $viewModel.hotkeySkip) {
                        timerViewModel?.refreshHotkeysFromDefaults()
                    }
                    Button("Reset Shortcuts to Defaults") {
                        viewModel.resetHotkeysToDefaults()
                        timerViewModel?.refreshHotkeysFromDefaults()
                    }
                    .controlSize(.small)
                }
            }

            Section("Apple Calendar") {
                Toggle("Log completed focus sessions to Calendar", isOn: $viewModel.calendarSyncEnabled)
                TextField("Calendar Name", text: $viewModel.calendarName)
                Toggle("Warn before upcoming meetings & offer auto-fit", isOn: $viewModel.calendarMeetingGuardEnabled)
            }

            Section("Apple Shortcuts & Automation") {
                TextField(
                    "Shortcut on Focus Start",
                    text: $viewModel.shortcutOnFocusStart,
                    prompt: Text("e.g. Enable Work Focus")
                )
                TextField(
                    "Shortcut on Break Start",
                    text: $viewModel.shortcutOnBreakStart,
                    prompt: Text("Optional Shortcut name")
                )
                TextField(
                    "Shortcut on Session Complete",
                    text: $viewModel.shortcutOnSessionComplete,
                    prompt: Text("Optional Shortcut name")
                )
#if !MAC_APP_STORE
                Toggle("Auto-pause Apple Music & Spotify on breaks", isOn: $viewModel.mediaAutoPauseEnabled)
#endif
                Text(
                    "Configure FocusBar in System Settings → Focus Filters to react to macOS Focus Modes automatically."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Idle & Distraction Guard") {
                Toggle("Detect away/idle time during focus", isOn: $viewModel.idleDetectionEnabled)
                Stepper(
                    "Idle threshold: \(viewModel.idleThresholdMinutes) min",
                    value: $viewModel.idleThresholdMinutes,
                    in: 1...30
                )
                .monospacedDigit()
                Toggle("Guard against distracting apps during focus", isOn: $viewModel.distractionGuardEnabled)
                if viewModel.distractionGuardEnabled {
                    Picker("Enforcement", selection: $viewModel.distractionGuardMode) {
                        ForEach(DistractionGuardMode.allCases, id: \.rawValue) { mode in
                            Text(mode.displayName).tag(mode.rawValue)
                        }
                    }
                    let selectedGuardMode = DistractionGuardMode(rawValue: viewModel.distractionGuardMode) ?? .shield
                    Text(selectedGuardMode.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        let count = parsedBlockedBundleIDs.count
                        Text(count == 0 ? "No apps selected" : "\(count) app\(count == 1 ? "" : "s") guarded")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Choose Apps...") {
                            showingAppPicker = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    TextField("Custom bundle IDs (comma-separated)", text: $viewModel.blockedBundleIDs)
                        .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct SettingsDisplayTab: View {
    @Binding var viewModel: SettingsViewModel
    let timerViewModel: TimerViewModel?

    var body: some View {
        Form {
            Section("Menu Bar") {
                Picker("Display Mode", selection: $viewModel.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases, id: \.rawValue) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                Toggle("Show estimated end time (e.g. 23:57 · 11:30)", isOn: $viewModel.showEndTimeInMenuBar)
            }
            Section("Floating Widget") {
                Picker("Widget Size", selection: $viewModel.floatingWidgetSize) {
                    ForEach(FloatingWidgetSize.allCases, id: \.self) { sizeOption in
                        Text(sizeOption.displayName).tag(sizeOption.rawValue)
                    }
                }
                .onChange(of: viewModel.floatingWidgetSize) { _, newValue in
                    if let sizeOption = FloatingWidgetSize(rawValue: newValue) {
                        timerViewModel?.floatingWidgetSize = sizeOption
                    }
                }
                Button(timerViewModel?.isFloatingTimerVisible == true ? "Hide Floating Widget" : "Show Floating Widget") {
                    timerViewModel?.toggleFloatingTimer()
                }
                Text("Drag anywhere on screen to place. Right-click the widget to switch sizes or lock its position.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Open main window on launch", isOn: $viewModel.openMainWindowOnLaunch)
                Toggle("Launch at Login", isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: { viewModel.setLaunchAtLogin($0) }
                ))
                if let error = viewModel.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Text("Closing the main window keeps FocusBar active in the top-right menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
