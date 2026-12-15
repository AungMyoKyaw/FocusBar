import SwiftUI
import SwiftData
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    var timerViewModel: TimerViewModel?
    @State private var viewModel: SettingsViewModel
    @State private var newPresetName: String = ""
    @State private var dataError: AppError?
    @State private var dataStatusMessage: String?
    private enum SettingsTab: String, CaseIterable, Identifiable {
        case timer = "Timer"
        case audio = "Audio"
        case integrations = "Integrations"
        case display = "Display"
        case goals = "Goals"
        case data = "Data"
        case about = "About"

        var id: String { rawValue }
        var systemImage: String {
            switch self {
            case .timer: return "timer"
            case .audio: return "speaker.wave.2"
            case .integrations: return "bolt.horizontal"
            case .display: return "menubar.rectangle"
            case .goals: return "target"
            case .data: return "square.and.arrow.up"
            case .about: return "info.circle"
            }
        }
    }

    @State private var selectedTab: SettingsTab = .timer
    @State private var confirmingReset = false
    @State private var showingAppPicker = false
    private let exportService: ExportService
    private let fallbackSoundService = SoundService()

    init(timerViewModel: TimerViewModel? = nil, defaults: UserDefaults = .standard) {
        self.timerViewModel = timerViewModel
        _viewModel = State(initialValue: SettingsViewModel(defaults: defaults))
        self.exportService = ExportService(defaults: defaults)
    }

    private var activeSoundService: SoundService {
        timerViewModel?.soundService ?? fallbackSoundService
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.systemImage)
                                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                            Text(tab.rawValue)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        }
                        .foregroundStyle(isSelected ? FocusBarTheme.focusAccent : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? FocusBarTheme.focusAccent.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.rawValue)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            Group {
                switch selectedTab {
                case .timer: timerTab
                case .audio: audioTab
                case .integrations: integrationsTab
                case .display: displayTab
                case .goals: goalsTab
                case .data: dataTab
                case .about: aboutTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 560, minHeight: 600)
        .onAppear {
            viewModel.reloadFromDefaults()
        }
        .onChange(of: timerViewModel?.ambientSoundMode) { _, newMode in
            if let newMode, viewModel.ambientSoundMode != newMode.rawValue {
                viewModel.ambientSoundMode = newMode.rawValue
            }
        }
        .sheet(isPresented: $showingAppPicker) {
            DistractionAppPickerSheet(blockedBundleIDs: $viewModel.blockedBundleIDs)
        }
    }

    private var parsedBlockedBundleIDs: [String] {
        viewModel.blockedBundleIDs
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    // MARK: - Timer

    private var timerTab: some View {
        Form {
            Section("Built-in Presets") {
                HStack(spacing: 8) {
                    ForEach(TimerPreset.builtInDefaults) { preset in
                        Button(preset.name) {
                            viewModel.applyPreset(preset)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Section("Custom Presets") {
                if !viewModel.customPresets.isEmpty {
                    ForEach(viewModel.customPresets) { preset in
                        HStack {
                            Button("\(preset.name) (\(preset.focusMinutes)/\(preset.shortBreakMinutes)/\(preset.longBreakMinutes))") {
                                viewModel.applyPreset(preset)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button(role: .destructive) {
                                viewModel.deleteCustomPreset(preset)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                HStack {
                    TextField("", text: $newPresetName, prompt: Text("New preset name (e.g. Deep Work)"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                    Button("Save Current") {
                        viewModel.saveCurrentAsPreset(name: newPresetName)
                        newPresetName = ""
                    }
                    .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("Session Durations") {
                Stepper("Focus: \(viewModel.pomodoroDuration) min", value: $viewModel.pomodoroDuration, in: 1...120)
                    .monospacedDigit()
                Stepper("Short Break: \(viewModel.shortBreakDuration) min", value: $viewModel.shortBreakDuration, in: 1...60)
                    .monospacedDigit()
                Stepper("Long Break: \(viewModel.longBreakDuration) min", value: $viewModel.longBreakDuration, in: 1...120)
                    .monospacedDigit()
            }

            Section("Cycle & Flow") {
                Stepper("Sessions until long break: \(viewModel.sessionsUntilLongBreak)", value: $viewModel.sessionsUntilLongBreak, in: 1...12)
                    .monospacedDigit()
                Toggle("Auto-start breaks", isOn: $viewModel.autoStartBreaks)
                Toggle("Auto-start focus sessions", isOn: $viewModel.autoStartFocus)
                Text("Auto-start pauses automatically when your Mac is locked, asleep, or idle.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Overtime mode (count up past 00:00)", isOn: $viewModel.overtimeEnabled)
            }

            Section("Break Overlay") {
                Toggle("Full-screen break overlay", isOn: $viewModel.breakOverlayEnabled)
                if viewModel.breakOverlayEnabled {
                    Picker("Strictness", selection: $viewModel.breakOverlayStrictness) {
                        ForEach(BreakOverlayStrictness.allCases, id: \.rawValue) { mode in
                            Text(mode.displayName).tag(mode.rawValue)
                        }
                    }
                    let selectedStrictness = BreakOverlayStrictness(rawValue: viewModel.breakOverlayStrictness) ?? .friction
                    Text(selectedStrictness.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Stepper("Pre-break warning: \(viewModel.breakOverlayWarningSeconds)s", value: $viewModel.breakOverlayWarningSeconds, in: 0...60, step: 5)
                        .monospacedDigit()
                    Toggle("Pause during calls & screen sharing", isOn: $viewModel.breakOverlaySuppressInCalls)
                    Toggle("Show 4-4-4-4 breathing cue on break overlay", isOn: $viewModel.breakBreathingGuideEnabled)
                }
                Button("Preview Break Overlay") {
                    timerViewModel?.previewBreakOverlay()
                }
                .buttonStyle(.bordered)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Audio & Notifications

    private var audioTab: some View {
        Form {
            Section("Notifications") {
                Toggle("Notification Banners", isOn: $viewModel.bannerEnabled)
                Toggle("Completion Sound", isOn: $viewModel.soundEnabled)
            }

            Section("Chimes") {
                HStack {
                    Picker("Focus Complete", selection: $viewModel.focusEndSound) {
                        ForEach(ChimeSound.allCases, id: \.rawValue) { sound in
                            Text(sound.displayName).tag(sound.rawValue)
                        }
                    }
                    Button("Preview") {
                        let sound = ChimeSound(rawValue: viewModel.focusEndSound) ?? .glass
                        activeSoundService.playChime(
                            sound,
                            volume: Float(viewModel.soundVolume),
                            customFilePath: viewModel.customFocusChimePath
                        )
                    }
                    .controlSize(.small)
                }

                HStack {
                    Picker("Break Complete", selection: $viewModel.breakEndSound) {
                        ForEach(ChimeSound.allCases, id: \.rawValue) { sound in
                            Text(sound.displayName).tag(sound.rawValue)
                        }
                    }
                    Button("Preview") {
                        let sound = ChimeSound(rawValue: viewModel.breakEndSound) ?? .ping
                        activeSoundService.playChime(
                            sound,
                            volume: Float(viewModel.soundVolume),
                            customFilePath: viewModel.customBreakChimePath
                        )
                    }
                    .controlSize(.small)
                }

                Slider(value: $viewModel.soundVolume, in: 0...1) {
                    Text("Chime Volume")
                }

                HStack {
                    Text("Custom Focus Chime")
                    Spacer()
                    Text(viewModel.customFocusChimePath.isEmpty ? "Built-in" : URL(fileURLWithPath: viewModel.customFocusChimePath).lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button("Import...") { Task { await importCustomChime(forFocus: true) } }
                        .controlSize(.small)
                    if !viewModel.customFocusChimePath.isEmpty {
                        Button("Clear") { viewModel.customFocusChimePath = "" }
                            .controlSize(.small)
                    }
                }

                HStack {
                    Text("Custom Break Chime")
                    Spacer()
                    Text(viewModel.customBreakChimePath.isEmpty ? "Built-in" : URL(fileURLWithPath: viewModel.customBreakChimePath).lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button("Import...") { Task { await importCustomChime(forFocus: false) } }
                        .controlSize(.small)
                    if !viewModel.customBreakChimePath.isEmpty {
                        Button("Clear") { viewModel.customBreakChimePath = "" }
                            .controlSize(.small)
                    }
                }
            }

            Section("Offline Ambient Soundscape & Mixer") {
                Picker("Focus Sound", selection: $viewModel.ambientSoundMode) {
                    ForEach(AmbientSoundMode.allCases, id: \.rawValue) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                .onChange(of: viewModel.ambientSoundMode) { _, newValue in
                    if let mode = AmbientSoundMode(rawValue: newValue) {
                        timerViewModel?.ambientSoundMode = mode
                    }
                }

                Slider(value: $viewModel.ambientVolume, in: 0...1) {
                    Text("Master Ambient Volume")
                }
                .onChange(of: viewModel.ambientVolume) { _, newVol in
                    timerViewModel?.soundService.updateAmbientVolume(Float(newVol))
                }

                if viewModel.ambientSoundMode == AmbientSoundMode.customMix.rawValue {
                    HStack(spacing: 6) {
                        Button("Deep Rain") { applyMix(.deepRain) }
                        Button("Cozy Study") { applyMix(.cozyStudy) }
                        Button("Gamma 40Hz") { applyMix(.gammaFocus) }
                        Button("Swiss Desk") { applyMix(.swissDesk) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    ForEach(SoundscapeLayer.allCases) { layer in
                        HStack(spacing: 8) {
                            Image(systemName: layer.symbolName)
                                .frame(width: 16)
                                .foregroundStyle(.secondary)
                            Text(layer.displayName)
                                .font(.caption)
                                .frame(width: 120, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(viewModel.soundscapeMix.level(for: layer)) },
                                    set: { newVal in
                                        var updated = viewModel.soundscapeMix
                                        updated.setLevel(Float(newVal), for: layer)
                                        viewModel.soundscapeMix = updated
                                        timerViewModel?.soundService.updateMix(updated)
                                    }
                                ),
                                in: 0...1
                            )
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Integrations

    private var integrationsTab: some View {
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
                TextField("Shortcut on Focus Start", text: $viewModel.shortcutOnFocusStart, prompt: Text("e.g. Enable Work Focus"))
                TextField("Shortcut on Break Start", text: $viewModel.shortcutOnBreakStart, prompt: Text("Optional Shortcut name"))
                TextField("Shortcut on Session Complete", text: $viewModel.shortcutOnSessionComplete, prompt: Text("Optional Shortcut name"))
#if !MAC_APP_STORE
                Toggle("Auto-pause Apple Music & Spotify on breaks", isOn: $viewModel.mediaAutoPauseEnabled)
#endif
                Text("Configure FocusBar in System Settings → Focus Filters to react to macOS Focus Modes automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Idle & Distraction Guard") {
                Toggle("Detect away/idle time during focus", isOn: $viewModel.idleDetectionEnabled)
                Stepper("Idle threshold: \(viewModel.idleThresholdMinutes) min", value: $viewModel.idleThresholdMinutes, in: 1...30)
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

    // MARK: - Display

    private var displayTab: some View {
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
                Button("Toggle Floating Widget") {
                    timerViewModel?.toggleFloatingTimer()
                }
                Text("Drag anywhere on screen to place. Right-click the widget to switch sizes or lock its position.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: { viewModel.setLaunchAtLogin($0) }
                ))
                if let error = viewModel.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Goals

    private var goalsTab: some View {
        Form {
            Section("Daily Goal") {
                Stepper("Pomodoros per day: \(viewModel.dailyGoal)", value: $viewModel.dailyGoal, in: 1...20)
                    .monospacedDigit()
                Text("Complete this many focus sessions to maintain your daily streak.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ProjectsSettingsSection()
        }
        .formStyle(.grouped)
    }

    // MARK: - Data

    private var dataTab: some View {
        Form {
            Section("Export") {
                HStack(spacing: 12) {
                    Button("Export JSON Backup...") {
                        runDataTask {
                            let sessions = try modelContext.fetch(FetchDescriptor<Session>())
                            let achievements = try modelContext.fetch(FetchDescriptor<Achievement>())
                            let stats = try modelContext.fetch(FetchDescriptor<DailyStats>())
                            if let url = try await exportService.exportAll(
                                sessions: sessions,
                                achievements: achievements,
                                dailyStats: stats
                            ) {
                                dataStatusMessage = "Exported JSON to \(url.lastPathComponent)"
                            }
                        }
                    }

                    Button("Export CSV...") {
                        runDataTask {
                            let sessions = try modelContext.fetch(FetchDescriptor<Session>())
                            if let url = try await exportService.exportCSV(sessions: sessions) {
                                dataStatusMessage = "Exported CSV to \(url.lastPathComponent)"
                            }
                        }
                    }

                    Button("Export Markdown...") {
                        runDataTask {
                            let sessions = try modelContext.fetch(FetchDescriptor<Session>())
                            let stats = try modelContext.fetch(FetchDescriptor<DailyStats>())
                            if let url = try await exportService.exportMarkdown(sessions: sessions, dailyStats: stats) {
                                dataStatusMessage = "Exported Markdown to \(url.lastPathComponent)"
                            }
                        }
                    }
                }
            }

            Section("iCloud Sync (Opt-in)") {
                Toggle("Sync sessions & projects via private iCloud", isOn: $viewModel.iCloudSyncEnabled)
                Text("Off by default (zero network calls). Uses your own private Apple iCloud container — zero developer servers or telemetry. Relaunch FocusBar after changing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Restore") {
                Button("Import JSON Backup...") {
                    runDataTask {
                        if let summary = try await exportService.importFromJSON(modelContext: modelContext) {
                            viewModel.reloadFromDefaults()
                            timerViewModel?.gamificationViewModel.reloadFromDefaults()
                            dataStatusMessage = "Imported \(summary.sessionsImported) sessions, \(summary.achievementsImported) badges, \(summary.dailyStatsImported) daily records"
                        }
                    }
                }
            }

            Section("Reset") {
                Button("Reset All Local Data...", role: .destructive) {
                    confirmingReset = true
                }
                .confirmationDialog(
                    "Reset all FocusBar sessions, achievements, XP, and streaks?",
                    isPresented: $confirmingReset,
                    titleVisibility: .visible
                ) {
                    Button("Reset Everything", role: .destructive) {
                        do {
                            try exportService.resetAllData(modelContext: modelContext)
                            viewModel.reloadFromDefaults()
                            timerViewModel?.gamificationViewModel.reloadFromDefaults()
                            dataStatusMessage = "All local data has been reset."
                        } catch {
                            dataError = .dataError(error.localizedDescription)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }

            if let dataStatusMessage {
                Text(dataStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
            if let dataError {
                Text(dataError.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - About

    private var aboutTab: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 48, height: 48)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("FocusBar")
                            .font(.headline)
                        Text("Version \(Constants.appVersion) (\(Constants.appBuildNumber))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text("100% Free & Open Source (MIT License)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

#if !MAC_APP_STORE
            Section("Updates") {
                HStack {
                    Button(viewModel.isCheckingUpdates ? "Checking..." : "Check for Updates") {
                        Task { await viewModel.checkForUpdates() }
                    }
                    .disabled(viewModel.isCheckingUpdates)

                    Spacer()

                    if let status = viewModel.updateStatus {
                        switch status {
                        case .upToDate(let current):
                            Text("Up to date (v\(current))")
                                .font(.caption)
                                .foregroundStyle(.green)
                        case .updateAvailable(let latest, let url):
                            Link("Download \(latest)", destination: url)
                                .font(.caption.weight(.semibold))
                        case .failed(let message):
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .lineLimit(1)
                        }
                    }
                }
            }
#endif

            Section("Links") {
                if let websiteURL = URL(string: Constants.websiteURL) {
                    Link("FocusBar Website", destination: websiteURL)
                }
                if let feedbackURL = URL(string: Constants.feedbackURL) {
                    Link("Report an Issue on GitHub", destination: feedbackURL)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func applyMix(_ mix: SoundscapeMix) {
        viewModel.soundscapeMix = mix
        timerViewModel?.soundService.updateMix(mix)
    }

    @MainActor
    private func importCustomChime(forFocus: Bool) async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false

        let response: NSApplication.ModalResponse
        let hostWindow = [NSApp.keyWindow, NSApp.mainWindow]
            .compactMap { $0 }
            .first { $0.isVisible && !$0.className.contains("Popover") }
        if let hostWindow {
            hostWindow.makeFirstResponder(nil)
            response = await panel.beginSheetModal(for: hostWindow)
        } else {
            response = panel.runModal()
        }
        guard response == .OK, let srcURL = panel.url else { return }

        let fm = FileManager.default
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let chimesDir = appSupport.appendingPathComponent("FocusBar/CustomChimes", isDirectory: true)
            try? fm.createDirectory(at: chimesDir, withIntermediateDirectories: true)
            let dest = chimesDir.appendingPathComponent(srcURL.lastPathComponent)
            try? fm.removeItem(at: dest)
            if (try? fm.copyItem(at: srcURL, to: dest)) != nil {
                if forFocus {
                    viewModel.customFocusChimePath = dest.path
                } else {
                    viewModel.customBreakChimePath = dest.path
                }
                return
            }
        }
        if forFocus {
            viewModel.customFocusChimePath = srcURL.path
        } else {
            viewModel.customBreakChimePath = srcURL.path
        }
    }

    private func runDataTask(_ action: @escaping () async throws -> Void) {
        dataError = nil
        dataStatusMessage = nil
        Task {
            do {
                try await action()
            } catch let error as AppError {
                dataError = error
            } catch {
                dataError = .dataError(error.localizedDescription)
            }
        }
    }
}
