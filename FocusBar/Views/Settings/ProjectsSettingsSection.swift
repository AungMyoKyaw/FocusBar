import SwiftUI
import SwiftData

struct ProjectsSettingsSection: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Project.createdAt, order: .forward) private var projects: [Project]

    @State private var newName: String = ""
    @State private var selectedHex: String = "#E8412C"
    @State private var weeklyGoalMinutes: Int = 300
    @State private var saveError: String?

    private static let palette: [(hex: String, name: String)] = [
        ("#E8412C", "Red"),
        ("#F59E0B", "Amber"),
        ("#10B981", "Green"),
        ("#3B82F6", "Blue"),
        ("#8B5CF6", "Purple"),
        ("#EC4899", "Pink")
    ]

    var body: some View {
        Section("Projects") {
            if !projects.isEmpty {
                ForEach(projects) { project in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(project.color)
                            .frame(width: 10, height: 10)
                        Text(project.name)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(project.weeklyGoalMinutes / 60)h/wk")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            saveError = nil
                            modelContext.delete(project)
                            do {
                                try modelContext.save()
                            } catch {
                                LoggingService.logError(.dataError("Failed to delete project: \(error.localizedDescription)"), context: "ProjectsSettingsSection")
                                saveError = "Could not delete project: \(error.localizedDescription)"
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("", text: $newName, prompt: Text("New project (e.g. Client App, Thesis)"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            addProject()
                        }

                    Button("Add") {
                        addProject()
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(Self.palette, id: \.hex) { swatch in
                            let isSelected = selectedHex == swatch.hex
                            Button {
                                selectedHex = swatch.hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: swatch.hex) ?? .accentColor)
                                    .frame(width: 16, height: 16)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary, lineWidth: isSelected ? 2 : 0)
                                            .padding(-2)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(swatch.name) project color")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }

                    Spacer()

                    Stepper("Goal: \(weeklyGoalMinutes / 60)h/wk", value: $weeklyGoalMinutes, in: 60...3600, step: 60)
                        .font(.caption)
                        .monospacedDigit()
                }

                if let saveError {
                    Text(saveError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func addProject() {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        saveError = nil
        let project = Project(
            name: trimmed,
            colorHex: selectedHex,
            weeklyGoalMinutes: weeklyGoalMinutes
        )
        modelContext.insert(project)
        do {
            try modelContext.save()
            newName = ""
        } catch {
            LoggingService.logError(.dataError("Failed to save project: \(error.localizedDescription)"), context: "ProjectsSettingsSection")
            saveError = "Could not save project: \(error.localizedDescription)"
        }
    }
}
