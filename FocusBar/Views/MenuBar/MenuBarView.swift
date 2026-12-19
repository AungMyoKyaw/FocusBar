import SwiftUI
import SwiftData

struct MenuBarView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @AppStorage(UserDefaultsKeys.sessionsUntilLongBreak) private var sessionsUntilLongBreak =
        Constants.defaultSessionsUntilLongBreak
    @Query(sort: \Project.createdAt, order: .forward) private var projects: [Project]
    @State var timerViewModel: TimerViewModel
    @FocusState private var isTaskFieldFocused: Bool
    var onOpenWindow: ((String) -> Void)?

    private var activeAccent: Color {
        FocusBarTheme.accent(for: timerViewModel.currentSessionType)
    }

    var body: some View {
        VStack(spacing: 11) {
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

            headerSection
            ChronographDialView(timerViewModel: timerViewModel, activeAccent: activeAccent)
            ChronographTransportControls(
                timerViewModel: timerViewModel,
                activeAccent: activeAccent,
                isTaskFieldFocused: isTaskFieldFocused
            )
            quickTaskRow

            ReminderPicker(viewModel: timerViewModel.remindersViewModel)

            XPProgressView(
                currentXP: timerViewModel.gamificationViewModel.currentXP,
                xpForNextLevel: timerViewModel.gamificationViewModel.xpForNextLevel,
                currentLevel: timerViewModel.gamificationViewModel.currentLevel,
                levelTitle: timerViewModel.gamificationViewModel.levelTitle,
                xpProgress: timerViewModel.gamificationViewModel.xpProgress,
                currentStreak: timerViewModel.gamificationViewModel.currentStreak,
                accent: activeAccent
            )

            navigationDock
        }
        .padding(14)
        .frame(width: 352)
        .onAppear {
            timerViewModel.modelContext = modelContext
            timerViewModel.refreshUpcomingMeeting()
            syncSelectedProject()
        }
        .onChange(of: projects.count) { _, _ in
            syncSelectedProject()
        }
        .contextMenu {
            contextMenuItems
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

    @ViewBuilder
    private var contextMenuItems: some View {
        if timerViewModel.timerState == .idle {
            Button("Start Focus") { timerViewModel.startFocus() }
            if timerViewModel.breakOverlayController.isTransitionCountdownActive {
                Button("Stop") { timerViewModel.stopCycle() }
            }
        } else {
            Button(timerViewModel.timerState == .running ? "Pause" : "Resume") {
                timerViewModel.togglePauseResume()
            }
            Button("Extend +5m") { timerViewModel.extendActiveSession(by: 5) }
            Button("Skip Session") { timerViewModel.skip() }
            Button("Stop") { timerViewModel.stopCycle() }
            Button("Reset") { timerViewModel.reset() }
        }
        Divider()
        Button("Open FocusBar Window") {
            openAppWindow("main")
        }
        Button(timerViewModel.isFloatingTimerVisible ? "Hide Floating Timer" : "Show Floating Timer") {
            timerViewModel.toggleFloatingTimer()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 4) {
            if timerViewModel.timerState == .idle {
                modeSelector
            } else {
                activePhasePill
            }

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

            Button {
                openAppWindow("main")
            } label: {
                Image(systemName: "macwindow")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Open FocusBar Window (⌘0)")
            .accessibilityLabel("Open FocusBar window")
            .accessibilityHint("Opens the main FocusBar desktop window")

            cycleIndicator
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
                        .padding(.horizontal, 6.5)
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
        .fixedSize(horizontal: true, vertical: false)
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

    // MARK: - Quick Task & Tag

    private var quickTaskRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "pencil.line")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("What are you focusing on?", text: $timerViewModel.quickTaskTitle)
                .textFieldStyle(.plain)
                .font(.caption)
                .focused($isTaskFieldFocused)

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
    }

    // MARK: - Bottom Action Dock

    private func openAppWindow(_ id: String) {
        if let onOpenWindow {
            onOpenWindow(id)
        } else {
            openWindow(id: id)
            NSApp.activate()
        }
    }

    private var navigationDock: some View {
        HStack(spacing: 4) {
            MenuBarDockButton(title: "Stats", systemImage: "chart.bar", hint: "Opens the statistics window") {
                openAppWindow("stats")
            }
            .keyboardShortcut("1", modifiers: .command)

            MenuBarDockButton(title: "Badges", systemImage: "trophy", hint: "Opens the achievements window") {
                openAppWindow("achievements")
            }
            .keyboardShortcut("2", modifiers: .command)

            MenuBarDockButton(title: "Settings", systemImage: "gearshape", hint: "Opens the settings window") {
                openAppWindow("settings")
            }
            .keyboardShortcut(",", modifiers: .command)

            Divider()
                .frame(height: 22)
                .padding(.horizontal, 2)

            MenuBarDockButton(
                title: "Quit",
                systemImage: "power",
                hint: "Quits the application",
                isDestructive: true
            ) {
                NSApplication.shared.terminate(nil)
            }
            .frame(width: 48)
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
