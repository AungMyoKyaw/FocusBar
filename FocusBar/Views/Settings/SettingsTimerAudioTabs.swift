import SwiftUI

struct SettingsTimerTab: View {
    @Binding var viewModel: SettingsViewModel
    @Binding var newPresetName: String
    let onPreviewBreakOverlay: () -> Void

    var body: some View {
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
                            let summary = "\(preset.focusMinutes)/\(preset.shortBreakMinutes)/\(preset.longBreakMinutes)"
                            Button("\(preset.name) (\(summary))") {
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
                        .onSubmit {
                            guard !newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                            viewModel.saveCurrentAsPreset(name: newPresetName)
                            newPresetName = ""
                        }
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
                Stepper(
                    "Sessions until long break: \(viewModel.sessionsUntilLongBreak)",
                    value: $viewModel.sessionsUntilLongBreak,
                    in: 1...12
                )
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
                    let selectedStrictness = BreakOverlayStrictness(rawValue: viewModel.breakOverlayStrictness)
                        ?? .friction
                    Text(selectedStrictness.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Stepper(
                        "Pre-break warning: \(viewModel.breakOverlayWarningSeconds)s",
                        value: $viewModel.breakOverlayWarningSeconds,
                        in: 0...60,
                        step: 5
                    )
                    .monospacedDigit()
                    Toggle("Pause during calls & screen sharing", isOn: $viewModel.breakOverlaySuppressInCalls)
                    Toggle("Show 4-4-4-4 breathing cue on break overlay", isOn: $viewModel.breakBreathingGuideEnabled)
                }
                Button("Preview Break Overlay") {
                    onPreviewBreakOverlay()
                }
                .buttonStyle(.bordered)
            }
        }
        .formStyle(.grouped)
    }
}

struct SettingsAudioTab: View {
    @Binding var viewModel: SettingsViewModel
    let activeSoundService: SoundService
    let timerViewModel: TimerViewModel?
    let onImportCustomChime: (Bool) -> Void

    var body: some View {
        Form {
            Section("Notifications") {
                Toggle("Notification Banners", isOn: $viewModel.bannerEnabled)
                Toggle("Completion Sound", isOn: $viewModel.soundEnabled)
            }

            chimeSection
            ambientSection
        }
        .formStyle(.grouped)
    }

    private var chimeSection: some View {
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

            customChimeRow(
                title: "Custom Focus Chime",
                path: $viewModel.customFocusChimePath,
                onImport: { onImportCustomChime(true) }
            )
            customChimeRow(
                title: "Custom Break Chime",
                path: $viewModel.customBreakChimePath,
                onImport: { onImportCustomChime(false) }
            )
        }
    }

    private func customChimeRow(
        title: String,
        path: Binding<String>,
        onImport: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            let label = path.wrappedValue.isEmpty
                ? "Built-in"
                : URL(fileURLWithPath: path.wrappedValue).lastPathComponent
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button("Import...", action: onImport)
                .controlSize(.small)
            if !path.wrappedValue.isEmpty {
                Button("Clear") { path.wrappedValue = "" }
                    .controlSize(.small)
            }
        }
    }

    private var ambientSection: some View {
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

    private func applyMix(_ mix: SoundscapeMix) {
        viewModel.soundscapeMix = mix
        timerViewModel?.soundService.updateMix(mix)
    }
}
