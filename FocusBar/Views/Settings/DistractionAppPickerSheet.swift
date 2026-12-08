import SwiftUI
import AppKit

struct DistractionAppPickerSheet: View {
    @Binding var blockedBundleIDs: String
    @Environment(\.dismiss) private var dismiss

    @State private var installedApps: [InstalledAppInfo] = []
    @State private var searchText: String = ""

    private var selectedSet: Set<String> {
        Set(
            blockedBundleIDs
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
    }

    private var filteredApps: [InstalledAppInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return installedApps }
        return installedApps.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.bundleID.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Choose Distracting Apps")
                    .font(.headline)
                Spacer()
                Text("\(selectedSet.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            TextField("Search installed apps...", text: $searchText)
                .textFieldStyle(.roundedBorder)

            List(filteredApps) { app in
                let isSelected = selectedSet.contains(app.bundleID.lowercased())
                HStack(spacing: 10) {
                    if !app.path.isEmpty {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                            .resizable()
                            .frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "app")
                            .frame(width: 22, height: 22)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.name)
                            .font(.subheadline.weight(.medium))
                        Text(app.bundleID)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Toggle("", isOn: Binding(
                        get: { isSelected },
                        set: { enabled in toggleApp(app.bundleID, enabled: enabled) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleApp(app.bundleID, enabled: !isSelected)
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 300)

            HStack {
                if !selectedSet.isEmpty {
                    Button("Clear All", role: .destructive) {
                        blockedBundleIDs = ""
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 440, height: 460)
        .onAppear {
            installedApps = InstalledAppsProvider.loadApps()
        }
    }

    private func toggleApp(_ bundleID: String, enabled: Bool) {
        var current = blockedBundleIDs
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let lower = bundleID.lowercased()
        current.removeAll { $0.lowercased() == lower }
        if enabled {
            current.append(bundleID)
        }
        blockedBundleIDs = current.joined(separator: ", ")
    }
}
