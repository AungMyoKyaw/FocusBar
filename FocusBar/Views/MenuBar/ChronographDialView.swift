import SwiftUI

struct ChronographDialView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(UserDefaultsKeys.sessionsUntilLongBreak) private var sessionsUntilLongBreak =
        Constants.defaultSessionsUntilLongBreak
    @AppStorage(UserDefaultsKeys.pomodoroDuration) private var pomodoroDuration = Constants.defaultPomodoroDuration
    @AppStorage(UserDefaultsKeys.shortBreakDuration) private var shortBreakDuration =
        Constants.defaultShortBreakDuration
    @AppStorage(UserDefaultsKeys.longBreakDuration) private var longBreakDuration = Constants.defaultLongBreakDuration

    let timerViewModel: TimerViewModel
    let activeAccent: Color

    var body: some View {
        let isIdle = timerViewModel.timerState == .idle
        let progress = isIdle ? 0 : timerViewModel.sessionProgress
        let timeText = isIdle ? idleDurationFormatted : timerViewModel.formattedTime

        ZStack {
            if timerViewModel.timerState == .running {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [activeAccent.opacity(0.10), .clear],
                            center: .center,
                            startRadius: 24,
                            endRadius: FocusBarTheme.ringSize * 0.56
                        )
                    )
            }

            ForEach(0..<60, id: \.self) { tick in
                let isMajor = tick % 5 == 0
                Rectangle()
                    .fill(Color.primary.opacity(isMajor ? 0.22 : 0.09))
                    .frame(width: isMajor ? 1.5 : 1, height: isMajor ? 6 : 3.5)
                    .offset(y: -(FocusBarTheme.ringSize / 2) + 12)
                    .rotationEffect(.degrees(Double(tick) * 6))
            }

            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: FocusBarTheme.ringLineWidth)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    activeAccent,
                    style: StrokeStyle(lineWidth: FocusBarTheme.ringLineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.25), value: progress)

            VStack(spacing: 3) {
                Text(timeText)
                    .font(.system(size: 38, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: !timerViewModel.isOvertime))
                    .foregroundStyle(timerViewModel.timerState == .paused ? .secondary : .primary)

                Text(statusCaption)
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(timerViewModel.isOvertime ? AnyShapeStyle(activeAccent) : AnyShapeStyle(.secondary))

                if isIdle {
                    durationNudgeControls
                        .padding(.top, 2)
                } else if !timerViewModel.isOvertime {
                    DurationNudgeButton(label: "+5m", hint: "Extend active session by 5 minutes") {
                        timerViewModel.extendActiveSession(by: 5)
                    }
                    .padding(.top, 2)
                }
            }
        }
        .frame(width: FocusBarTheme.ringSize, height: FocusBarTheme.ringSize)
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    private var idleDurationFormatted: String {
        let minutes: Int = switch timerViewModel.currentSessionType {
        case .pomodoro: pomodoroDuration
        case .shortBreak: shortBreakDuration
        case .longBreak: longBreakDuration
        }
        let safeMinutes = max(1, minutes)
        return String(format: "%02d:00", safeMinutes)
    }

    private var durationNudgeControls: some View {
        HStack(spacing: 8) {
            DurationNudgeButton(label: "-5m", hint: "Decrease duration by 5 minutes") {
                timerViewModel.adjustConfiguredDuration(by: -5)
            }
            DurationNudgeButton(label: "+5m", hint: "Increase duration by 5 minutes") {
                timerViewModel.adjustConfiguredDuration(by: 5)
            }
        }
    }

    private var statusCaption: String {
        if timerViewModel.isOvertime {
            return "OVERTIME"
        }
        switch timerViewModel.timerState {
        case .idle:
            return "READY"
        case .running:
            let total = max(1, sessionsUntilLongBreak)
            let current = min(timerViewModel.completedPomodorosInCycle + 1, total)
            return "SESSION \(current) OF \(total)"
        case .paused:
            return "PAUSED"
        }
    }
}

struct ChronographTransportControls: View {
    let timerViewModel: TimerViewModel
    let activeAccent: Color
    let isTaskFieldFocused: Bool

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 8) {
                transportControlsRow
            }
        } else {
            transportControlsRow
        }
    }

    @ViewBuilder
    private var transportControlsRow: some View {
        if timerViewModel.timerState == .idle {
            Button {
                timerViewModel.startFocus()
            } label: {
                Label("Start \(timerViewModel.currentSessionType.displayName)", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .focusGlassCapsule(tint: activeAccent, interactive: true)
            .spaceShortcut(enabled: !isTaskFieldFocused)
            .accessibilityHint("Starts a new \(timerViewModel.currentSessionType.displayName.lowercased()) session")
        } else if timerViewModel.isOvertime {
            HStack(spacing: 8) {
                StopCircleButton {
                    timerViewModel.stopCycle()
                }
                Button {
                    timerViewModel.completeOvertimeSession()
                } label: {
                    Label("Finish & Log", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusGlassCapsule(tint: activeAccent, interactive: true)
                .spaceShortcut(enabled: !isTaskFieldFocused)
            }
        } else {
            HStack(spacing: 8) {
                StopCircleButton {
                    timerViewModel.stopCycle()
                }

                Button {
                    timerViewModel.togglePauseResume()
                } label: {
                    let isPaused = timerViewModel.timerState == .paused
                    Label(
                        isPaused ? "Resume" : "Pause",
                        systemImage: isPaused ? "play.fill" : "pause.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isPaused ? .white : .primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusGlassCapsule(
                    tint: timerViewModel.timerState == .paused ? activeAccent : nil,
                    interactive: true
                )
                .spaceShortcut(enabled: !isTaskFieldFocused)
                .accessibilityLabel(timerViewModel.timerState == .paused ? "Resume timer" : "Pause timer")
                .accessibilityHint(
                    timerViewModel.timerState == .paused
                        ? "Resumes the current session"
                        : "Pauses the current session"
                )

                Button {
                    timerViewModel.skip()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.75))
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .focusGlassCapsule(interactive: true)
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .help("Skip to next session")
                .accessibilityLabel("Skip session")
                .accessibilityHint("Advances to the next session without awarding XP")
            }
        }
    }
}

private struct DurationNudgeButton: View {
    let label: String
    let hint: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isHovered ? .primary : .secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Color.primary.opacity(isHovered ? 0.12 : 0.06),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }
}

private struct StopCircleButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "stop.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isHovered ? .white : .primary.opacity(0.75))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusGlassCapsule(tint: isHovered ? .red : nil, interactive: true)
        .onHover { isHovered = $0 }
        .keyboardShortcut(".", modifiers: .command)
        .help("Stop cycle and return to Focus")
        .accessibilityLabel("Stop")
        .accessibilityHint("Stops the timer, cancels auto-flow, and returns to Focus")
    }
}

private extension View {
    @ViewBuilder
    func spaceShortcut(enabled: Bool) -> some View {
        if enabled {
            self.keyboardShortcut(.space, modifiers: [])
        } else {
            self
        }
    }
}
