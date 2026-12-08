import SwiftUI
import SwiftData

struct ProjectsSettingsSection: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Project.createdAt, order: .forward) private var projects: [Project]

    @State private var newName: String = ""
    @State private var selectedHex: String = "#E8412C"
    @State private var weeklyGoalMinutes: Int = 300

    private static let palette: [String] = [
        "#E8412C", "#F59E0B", "#10B981", "#3B82F6", "#8B5CF6", "#EC4899"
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
                            modelContext.delete(project)
                            try? modelContext.save()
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

                    Button("Add") {
                        addProject()
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(Self.palette, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex) ?? .accentColor)
                                .frame(width: 16, height: 16)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary, lineWidth: selectedHex == hex ? 2 : 0)
                                        .padding(-2)
                                )
                                .onTapGesture { selectedHex = hex }
                        }
                    }

                    Spacer()

                    Stepper("Goal: \(weeklyGoalMinutes / 60)h/wk", value: $weeklyGoalMinutes, in: 60...3600, step: 60)
                        .font(.caption)
                        .monospacedDigit()
                }
            }
        }
    }

    private func addProject() {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let project = Project(
            name: trimmed,
            colorHex: selectedHex,
            weeklyGoalMinutes: weeklyGoalMinutes
        )
        modelContext.insert(project)
        try? modelContext.save()
        newName = ""
    }
}
