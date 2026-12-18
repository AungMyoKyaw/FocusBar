import SwiftUI
import AppKit

struct SettingsGoalsTab: View {
    @Binding var viewModel: SettingsViewModel

    var body: some View {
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
}

struct SettingsDataTab: View {
    @Binding var confirmingReset: Bool
    let dataStatusMessage: String?
    let dataError: AppError?
    let onExportJSON: () -> Void
    let onExportCSV: () -> Void
    let onExportMarkdown: () -> Void
    let onImportJSON: () -> Void
    let onConfirmResetAll: () -> Void

    var body: some View {
        Form {
            Section("Export") {
                HStack(spacing: 12) {
                    Button("Export JSON Backup...", action: onExportJSON)
                    Button("Export CSV...", action: onExportCSV)
                    Button("Export Markdown...", action: onExportMarkdown)
                }
            }

            Section("Restore") {
                Button("Import JSON Backup...", action: onImportJSON)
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
                    Button("Reset Everything", role: .destructive, action: onConfirmResetAll)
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
}

struct SettingsAboutTab: View {
    let viewModel: SettingsViewModel

    var body: some View {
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
}
