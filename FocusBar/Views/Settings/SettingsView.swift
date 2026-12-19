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

    enum SettingsTab: String, CaseIterable, Identifiable {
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

    init(
        timerViewModel: TimerViewModel? = nil,
        defaults: UserDefaults = .standard,
        initialTab: SettingsTab = .timer
    ) {
        self.timerViewModel = timerViewModel
        _viewModel = State(initialValue: SettingsViewModel(defaults: defaults))
        _selectedTab = State(initialValue: initialTab)
        self.exportService = ExportService(defaults: defaults)
    }

    private var activeSoundService: SoundService {
        timerViewModel?.soundService ?? fallbackSoundService
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            if let dataError, selectedTab != .data {
                ErrorBannerView(error: dataError) {
                    self.dataError = nil
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 540, minHeight: 480)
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

    private var tabBar: some View {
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
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .timer:
            SettingsTimerTab(
                viewModel: $viewModel,
                newPresetName: $newPresetName,
                onPreviewBreakOverlay: { timerViewModel?.previewBreakOverlay() }
            )
        case .audio:
            SettingsAudioTab(
                viewModel: $viewModel,
                activeSoundService: activeSoundService,
                timerViewModel: timerViewModel,
                onImportCustomChime: { forFocus in
                    Task { await importCustomChime(forFocus: forFocus) }
                }
            )
        case .integrations:
            SettingsIntegrationsTab(
                viewModel: $viewModel,
                timerViewModel: timerViewModel,
                showingAppPicker: $showingAppPicker
            )
        case .display:
            SettingsDisplayTab(viewModel: $viewModel, timerViewModel: timerViewModel)
        case .goals:
            SettingsGoalsTab(viewModel: $viewModel)
        case .data:
            SettingsDataTab(
                confirmingReset: $confirmingReset,
                dataStatusMessage: dataStatusMessage,
                dataError: dataError,
                onExportJSON: { exportJSONBackup() },
                onExportCSV: { exportCSVBackup() },
                onExportMarkdown: { exportMarkdownReport() },
                onImportJSON: { importJSONBackup() },
                onConfirmResetAll: { resetAllLocalData() }
            )
        case .about:
            SettingsAboutTab(viewModel: viewModel)
        }
    }

    // MARK: - Data & File Helpers

    private func exportJSONBackup() {
        runDataTask {
            let sessions = try modelContext.fetch(FetchDescriptor<Session>())
            let achievements = try modelContext.fetch(FetchDescriptor<Achievement>())
            let stats = try modelContext.fetch(FetchDescriptor<DailyStats>())
            let projects = try modelContext.fetch(FetchDescriptor<Project>())
            if let url = try await exportService.exportAll(
                sessions: sessions,
                achievements: achievements,
                dailyStats: stats,
                projects: projects
            ) {
                dataStatusMessage = "Exported JSON to \(url.lastPathComponent)"
            }
        }
    }

    private func exportCSVBackup() {
        runDataTask {
            let sessions = try modelContext.fetch(FetchDescriptor<Session>())
            if let url = try await exportService.exportCSV(sessions: sessions) {
                dataStatusMessage = "Exported CSV to \(url.lastPathComponent)"
            }
        }
    }

    private func exportMarkdownReport() {
        runDataTask {
            let sessions = try modelContext.fetch(FetchDescriptor<Session>())
            let stats = try modelContext.fetch(FetchDescriptor<DailyStats>())
            if let url = try await exportService.exportMarkdown(sessions: sessions, dailyStats: stats) {
                dataStatusMessage = "Exported Markdown to \(url.lastPathComponent)"
            }
        }
    }

    private func importJSONBackup() {
        runDataTask {
            if let summary = try await exportService.importFromJSON(modelContext: modelContext) {
                viewModel.reloadFromDefaults()
                timerViewModel?.reloadFromPersistence()
                dataStatusMessage = "Imported \(summary.sessionsImported) sessions, "
                    + "\(summary.achievementsImported) badges, \(summary.dailyStatsImported) daily records"
            }
        }
    }

    private func resetAllLocalData() {
        dataError = nil
        dataStatusMessage = nil
        do {
            try exportService.resetAllData(modelContext: modelContext)
            viewModel.reloadFromDefaults()
            timerViewModel?.reloadFromPersistence()
            dataStatusMessage = "All local data has been reset."
        } catch {
            dataError = .dataError(error.localizedDescription)
        }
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

        let fileManager = FileManager.default
        guard let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            dataError = .dataError("Could not locate Application Support directory for custom chimes.")
            return
        }
        let chimesDir = appSupport.appendingPathComponent("FocusBar/CustomChimes", isDirectory: true)
        do {
            try fileManager.createDirectory(at: chimesDir, withIntermediateDirectories: true)
            let dest = chimesDir.appendingPathComponent(srcURL.lastPathComponent)
            if srcURL.standardizedFileURL != dest.standardizedFileURL {
                if fileManager.fileExists(atPath: dest.path) {
                    try fileManager.removeItem(at: dest)
                }
                try fileManager.copyItem(at: srcURL, to: dest)
            }
            assignChimePath(dest.path, forFocus: forFocus)
        } catch {
            dataError = .dataError("Failed to import custom chime: \(error.localizedDescription)")
        }
    }

    private func assignChimePath(_ path: String, forFocus: Bool) {
        if forFocus {
            viewModel.customFocusChimePath = path
        } else {
            viewModel.customBreakChimePath = path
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
