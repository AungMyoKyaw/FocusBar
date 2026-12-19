import SwiftUI
import SwiftData

enum MainWindowSection: String, CaseIterable, Identifiable {
    case statistics = "Statistics"
    case achievements = "Achievements"
    case settings = "Settings"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .statistics: return "chart.bar"
        case .achievements: return "trophy"
        case .settings: return "gearshape"
        }
    }
}

@Observable
final class MainWindowNavigationState {
    var selectedSection: MainWindowSection

    init(selectedSection: MainWindowSection = .statistics) {
        self.selectedSection = selectedSection
    }
}

struct MainWindowView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.sessionsUntilLongBreak) private var sessionsUntilLongBreak =
        Constants.defaultSessionsUntilLongBreak
    @Query(sort: \Project.createdAt, order: .forward) private var projects: [Project]
    @State var timerViewModel: TimerViewModel
    @State private var localNavigationState: MainWindowNavigationState
    @FocusState private var isTaskFieldFocused: Bool

    private let externalNavigationState: MainWindowNavigationState?
    private let defaults: UserDefaults

    private var activeNavigationState: MainWindowNavigationState {
        externalNavigationState ?? localNavigationState
    }

    init(
        timerViewModel: TimerViewModel,
        defaults: UserDefaults = .standard,
        initialSection: MainWindowSection = .statistics,
        navigationState: MainWindowNavigationState? = nil
    ) {
        _timerViewModel = State(initialValue: timerViewModel)
        _localNavigationState = State(initialValue: MainWindowNavigationState(selectedSection: initialSection))
        self.externalNavigationState = navigationState
        self.defaults = defaults
    }

    private var activeAccent: Color {
        FocusBarTheme.accent(for: timerViewModel.currentSessionType)
    }

    var body: some View {
        HStack(spacing: 0) {
            chronographColumn
                .frame(width: 348)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            VStack(spacing: 0) {
                workspaceBar
                Divider()
                detailWorkspace
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 990, minHeight: 600)
        .onAppear {
            timerViewModel.modelContext = modelContext
            timerViewModel.refreshUpcomingMeeting()
            syncSelectedProject()
        }
        .onChange(of: projects.count) { _, _ in
            syncSelectedProject()
        }
    }

    private func syncSelectedProject() {
        guard let pid = timerViewModel.selectedProjectId else { return }
        if let match = projects.first(where: { $0.id == pid }) {
            timerViewModel.selectedProjectName = match.name
        } else {
            timerViewModel.selectedProjectId = nil
            timerViewModel.selectedProjectName = nil
        }
    }

    // MARK: - Left Chronograph Console

    private var chronographColumn: some View {
        VStack(spacing: 0) {
            consoleHeader
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    activeBanners

                    HStack(spacing: 8) {
                        if timerViewModel.timerState == .idle {
                            modeSelector
                        } else {
                            activePhasePill
                        }

                        Spacer(minLength: 4)

                        cycleIndicator
                    }

                    ChronographDialView(timerViewModel: timerViewModel, activeAccent: activeAccent)
                    ChronographTransportControls(
                        timerViewModel: timerViewModel,
                        activeAccent: activeAccent,
                        isTaskFieldFocused: isTaskFieldFocused
                    )
                    quickTaskRow
                    ReminderPicker(viewModel: timerViewModel.remindersViewModel)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }

            Divider()
                .padding(.horizontal, 16)

            XPProgressView(
                currentXP: timerViewModel.gamificationViewModel.currentXP,
                xpForNextLevel: timerViewModel.gamificationViewModel.xpForNextLevel,
                currentLevel: timerViewModel.gamificationViewModel.currentLevel,
                levelTitle: timerViewModel.gamificationViewModel.levelTitle,
                xpProgress: timerViewModel.gamificationViewModel.xpProgress,
                currentStreak: timerViewModel.gamificationViewModel.currentStreak,
                accent: activeAccent
            )
            .padding(16)
        }
    }

    private var consoleHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: timerViewModel.menuBarSystemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(activeAccent)
                .accessibilityHidden(true)

            Text("FocusBar")
                .font(.headline)

            HStack(spacing: 4) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 10, weight: .medium))
                Text("Menu Bar")
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .help("FocusBar stays active in the top-right menu bar when you close this window.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Active in menu bar")
            .accessibilityHint("FocusBar stays active in the top-right menu bar when you close this window")

            Spacer(minLength: 4)

            Button {
                timerViewModel.cycleAmbientSound()
            } label: {
                let isOff = timerViewModel.ambientSoundMode == .off
                Image(systemName: timerViewModel.ambientSoundMode.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOff ? AnyShapeStyle(.secondary) : AnyShapeStyle(activeAccent))
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Ambient Sound: \(timerViewModel.ambientSoundMode.displayName)")
            .accessibilityLabel("Cycle ambient sound")
            .accessibilityHint("Switches the offline focus soundscape mode")

            Button {
                timerViewModel.toggleFloatingTimer()
            } label: {
                let isVisible = timerViewModel.isFloatingTimerVisible
                Image(systemName: isVisible ? "pip.fill" : "pip")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isVisible ? AnyShapeStyle(activeAccent) : AnyShapeStyle(.secondary))
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Toggle Floating Mini-Timer")
            .accessibilityLabel("Toggle floating mini-timer")
            .accessibilityHint("Shows or hides the always-on-top mini timer widget")
        }
    }

    @ViewBuilder
    private var activeBanners: some View {
        if let error = timerViewModel.displayError {
            ErrorBannerView(error: error) {
                timerViewModel.clearError()
            }
        }

        if let awaySeconds = timerViewModel.pendingIdleTrimSeconds {
            IdleTrimBanner(
                awaySeconds: awaySeconds,
                onTrim: { timerViewModel.trimIdleTime() },
                onDismiss: { timerViewModel.dismissIdlePrompt() }
            )
        }

        if let promptReminder = timerViewModel.completedReminderPrompt {
            ReminderCompleteBanner(
                reminder: promptReminder,
                onComplete: { timerViewModel.completeLinkedReminder() },
                onDismiss: { timerViewModel.dismissReminderPrompt() }
            )
        }

        if timerViewModel.timerState == .idle,
           let meeting = timerViewModel.upcomingMeeting,
           meeting.minutesUntilStart() <= 60 {
            UpcomingMeetingBanner(meeting: meeting) { fitMinutes in
                timerViewModel.selectSessionType(.pomodoro)
                timerViewModel.startFocus(duration: fitMinutes)
            }
        }
    }

    private var modeSelector: some View {
        HStack(spacing: 2) {
            ForEach(SessionType.allCases, id: \.self) { type in
                let isSelected = timerViewModel.currentSessionType == type
                let label: String = switch type {
                case .pomodoro: "Focus"
                case .shortBreak: "Short"
                case .longBreak: "Long"
                }

                Button {
                    timerViewModel.selectSessionType(type)
                } label: {
                    Text(label)
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? activeAccent : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            isSelected ? activeAccent.opacity(0.14) : Color.clear,
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Switch to \(type.displayName)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private var activePhasePill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(activeAccent)
                .frame(width: 6, height: 6)
                .opacity(timerViewModel.timerState == .paused ? 0.45 : 1.0)

            Text(timerViewModel.isOvertime ? "Overtime" : timerViewModel.currentSessionType.displayName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(activeAccent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(activeAccent.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Current session: \(timerViewModel.currentSessionType.displayName)")
    }

    private var cycleIndicator: some View {
        let total = max(1, sessionsUntilLongBreak)
        let completed = timerViewModel.completedPomodorosInCycle

        return HStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(0..<min(total, 6), id: \.self) { index in
                    Circle()
                        .fill(index < completed ? activeAccent : Color.primary.opacity(0.18))
                        .frame(width: 4, height: 4)
                }
            }
            Text("\(completed)/\(total)")
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(completed) of \(total) focus sessions in cycle")
    }

    private var quickTaskRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "pencil.line")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("What are you focusing on?", text: $timerViewModel.quickTaskTitle)
                .textFieldStyle(.plain)
                .font(.caption)
                .focused($isTaskFieldFocused)
                .accessibilityLabel("Current focus task")

            if !projects.isEmpty {
                projectMenu
            }

            tagMenu
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .focusCardSurface()
    }

    private var projectMenu: some View {
        let activeProj = projects.first(where: { $0.id == timerViewModel.selectedProjectId })
        return Menu {
            Button("No Project") {
                timerViewModel.selectedProjectId = nil
                timerViewModel.selectedProjectName = nil
            }
            Divider()
            ForEach(projects) { project in
                Button(project.name) {
                    timerViewModel.selectedProjectId = project.id
                    timerViewModel.selectedProjectName = project.name
                }
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(activeProj?.color ?? Color.secondary.opacity(0.4))
                    .frame(width: 6, height: 6)
                Text(activeProj?.name ?? "Project")
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(activeProj == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Project filter")
    }

    private var tagMenu: some View {
        let tagEmpty = timerViewModel.quickTaskTag.isEmpty
        return Menu {
            Button("No Tag") { timerViewModel.quickTaskTag = "" }
            Divider()
            ForEach(Constants.defaultTags, id: \.self) { tag in
                Button("#\(tag)") { timerViewModel.quickTaskTag = tag }
            }
        } label: {
            Text(tagEmpty ? "#Tag" : "#\(timerViewModel.quickTaskTag)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tagEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(activeAccent))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    tagEmpty ? Color.primary.opacity(0.06) : activeAccent.opacity(0.14),
                    in: Capsule()
                )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Session tag")
    }

    // MARK: - Right Detail Workspace

    private var workspaceBar: some View {
        let selectionBinding = Binding(
            get: { activeNavigationState.selectedSection },
            set: { activeNavigationState.selectedSection = $0 }
        )
        return HStack(spacing: 12) {
            Picker("Section", selection: selectionBinding) {
                ForEach(MainWindowSection.allCases) { section in
                    Label(section.rawValue, systemImage: section.systemImage)
                        .tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)
            .accessibilityLabel("Workspace section")
            .accessibilityHint("Switches between Statistics, Achievements, and Settings")

            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var detailWorkspace: some View {
        switch activeNavigationState.selectedSection {
        case .statistics:
            StatsView(defaults: defaults)
        case .achievements:
            AchievementsView()
        case .settings:
            SettingsView(timerViewModel: timerViewModel, defaults: defaults)
        }
    }
}
