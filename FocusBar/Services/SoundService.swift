import Foundation
import AppKit
import AVFoundation
import os

nonisolated struct SoundControlState: Sendable {
    var mode: AmbientSoundMode = .off
    var targetVolume: Float = 0.35
    var brown: Float = 0
    var pink: Float = 0
    var white: Float = 0
    var rain: Float = 0
    var wind: Float = 0
    var fireplace: Float = 0
    var binaural: Float = 0
    var swissTick: Float = 0
}

/// Render-thread-only DSP state; never touched outside the AVAudioSourceNode render callback.
nonisolated final class SoundRenderDSPState: @unchecked Sendable {
    var brownLast: Float = 0
    var pinkB0: Float = 0
    var pinkB1: Float = 0
    var pinkB2: Float = 0
    var rainFilter: Float = 0
    var windFilter: Float = 0
    var windLFO: Double = 0
    var fireFilter: Float = 0
    var fireCrackleRemaining: Int = 0
    var binauralPhaseL: Double = 0
    var binauralPhaseR: Double = 0
    var tickSampleCounter: Int = 0
    var tickBurstRemaining: Int = 0
    var seed: UInt64 = 0x5DEECE66D
    var smoothedVolume: Float = 0
    var activeControl = SoundControlState()

    nonisolated init() {}
    nonisolated deinit {}
}

@MainActor
final class SoundService {
    nonisolated(unsafe) private var audioEngine: AVAudioEngine?
    nonisolated(unsafe) private var sourceNode: AVAudioSourceNode?
    private var customChimePlayer: AVAudioPlayer?
    private var currentMode: AmbientSoundMode = .off
    private var currentVolume: Float = 0.35
    private var currentMix: SoundscapeMix = .deepRain
    nonisolated(unsafe) private var configChangeObserver: NSObjectProtocol?

    private let controlLock = OSAllocatedUnfairLock(initialState: SoundControlState())

    func playChime(_ sound: ChimeSound, volume: Float = 0.7, customFilePath: String? = nil) {
        let clampedVol = min(max(volume, 0), 1)
        if let customFilePath, !customFilePath.isEmpty {
            let url = URL(fileURLWithPath: customFilePath)
            if FileManager.default.fileExists(atPath: url.path) {
                do {
                    let player = try AVAudioPlayer(contentsOf: url)
                    player.volume = clampedVol
                    player.play()
                    self.customChimePlayer = player
                    return
                } catch {
                    LoggingService.logError(.unknown("Custom chime failed: \(error.localizedDescription)"), context: "SoundService")
                }
            }
        }

        guard let name = sound.systemSoundName else { return }
        guard let nsSound = NSSound(named: NSSound.Name(name)) else {
            NSSound.beep()
            return
        }
        if nsSound.isPlaying {
            nsSound.stop()
        }
        nsSound.volume = clampedVol
        nsSound.play()
    }

    func startAmbient(mode: AmbientSoundMode, volume: Float, mix: SoundscapeMix? = nil) {
        let clampedVolume = min(max(volume, 0), 1)
        currentVolume = clampedVolume
        if let mix {
            currentMix = mix
        }

        if mode == .off {
            stopAmbient()
            return
        }

        applyControlState(mode: mode, volume: clampedVolume, mix: currentMix)

        if currentMode != .off && audioEngine?.isRunning == true {
            currentMode = mode
            return
        }

        currentMode = mode
        setupAndStartEngine()
    }

    func updateMix(_ mix: SoundscapeMix) {
        currentMix = mix
        if currentMode == .customMix {
            applyControlState(mode: .customMix, volume: currentVolume, mix: mix)
        }
    }

    func updateAmbientVolume(_ volume: Float) {
        let clampedVolume = min(max(volume, 0), 1)
        currentVolume = clampedVolume
        controlLock.withLock { state in
            state.targetVolume = clampedVolume
        }
    }

    func stopAmbient() {
        if currentMode == .off && audioEngine == nil && configChangeObserver == nil {
            return
        }
        currentMode = .off
        controlLock.withLock { state in
            state.mode = .off
            state.targetVolume = 0
        }
        teardownEngine()
    }

    var isAmbientRunning: Bool {
        currentMode != .off && audioEngine?.isRunning == true
    }

    private func applyControlState(mode: AmbientSoundMode, volume: Float, mix: SoundscapeMix) {
        controlLock.withLock { state in
            state.mode = mode
            state.targetVolume = volume
            switch mode {
            case .off:
                state.brown = 0; state.pink = 0; state.white = 0; state.rain = 0
                state.wind = 0; state.fireplace = 0; state.binaural = 0; state.swissTick = 0
            case .brownNoise:
                state.brown = 1; state.pink = 0; state.white = 0; state.rain = 0
                state.wind = 0; state.fireplace = 0; state.binaural = 0; state.swissTick = 0
            case .rain:
                state.brown = 0; state.pink = 0; state.white = 0; state.rain = 1
                state.wind = 0; state.fireplace = 0; state.binaural = 0; state.swissTick = 0
            case .swissTick:
                state.brown = 0; state.pink = 0; state.white = 0; state.rain = 0
                state.wind = 0; state.fireplace = 0; state.binaural = 0; state.swissTick = 1
            case .customMix:
                state.brown = mix.level(for: .brownNoise)
                state.pink = mix.level(for: .pinkNoise)
                state.white = mix.level(for: .whiteNoise)
                state.rain = mix.level(for: .rain)
                state.wind = mix.level(for: .wind)
                state.fireplace = mix.level(for: .fireplace)
                state.binaural = mix.level(for: .binauralGamma)
                state.swissTick = mix.level(for: .swissTick)
            }
        }
    }

    private func teardownEngine() {
        if let configChangeObserver {
            NotificationCenter.default.removeObserver(configChangeObserver)
            self.configChangeObserver = nil
        }
        audioEngine?.stop()
        if let node = sourceNode {
            audioEngine?.detach(node)
        }
        sourceNode = nil
        audioEngine = nil
    }

    nonisolated static func makeRenderBlock(
        sampleRate: Double,
        lock: OSAllocatedUnfairLock<SoundControlState>
    ) -> AVAudioSourceNodeRenderBlock {
        let dsp = SoundRenderDSPState()
        dsp.activeControl = lock.withLock { $0 }

        return { _, _, frameCount, audioBufferList -> OSStatus in
            if let control = lock.withLockIfAvailable({ $0 }) {
                dsp.activeControl = control
            }
            let ctrl = dsp.activeControl
            let targetVol = ctrl.targetVolume
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            let tickInterval = Int(sampleRate)
            let rampCoeff: Float = 0.002
            let twoPi = 2.0 * Double.pi
            let binStepL = twoPi * 200.0 / sampleRate
            let binStepR = twoPi * 240.0 / sampleRate
            let windLFOStep = twoPi * 0.14 / sampleRate

            guard ablPointer.count >= 1,
                  let leftPtr = ablPointer[0].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            let rightPtr = ablPointer.count > 1
                ? ablPointer[1].mData?.assumingMemoryBound(to: Float.self)
                : nil

            for i in 0..<frames {
                dsp.smoothedVolume += (targetVol - dsp.smoothedVolume) * rampCoeff
                dsp.seed = dsp.seed &* 6364136223846793005 &+ 1442695040888963407
                let white = Float(Int32(truncatingIfNeeded: dsp.seed >> 32)) / Float(Int32.max)

                var mono: Float = 0

                if ctrl.brown > 0.001 {
                    dsp.brownLast = (dsp.brownLast + (0.02 * white)) / 1.02
                    mono += dsp.brownLast * 3.2 * ctrl.brown
                }
                if ctrl.pink > 0.001 {
                    dsp.pinkB0 = 0.99765 * dsp.pinkB0 + white * 0.0990460
                    dsp.pinkB1 = 0.96300 * dsp.pinkB1 + white * 0.2965164
                    dsp.pinkB2 = 0.57000 * dsp.pinkB2 + white * 1.0526913
                    let pink = (dsp.pinkB0 + dsp.pinkB1 + dsp.pinkB2 + white * 0.1848) * 0.22
                    mono += pink * ctrl.pink
                }
                if ctrl.white > 0.001 {
                    mono += white * 0.25 * ctrl.white
                }
                if ctrl.rain > 0.001 {
                    dsp.rainFilter = dsp.rainFilter * 0.88 + white * 0.12
                    let droplet = (abs(white) > 0.996) ? white * 0.35 : 0
                    mono += (dsp.rainFilter * 1.4 + droplet) * ctrl.rain
                }
                if ctrl.wind > 0.001 {
                    dsp.windLFO += windLFOStep
                    if dsp.windLFO >= twoPi { dsp.windLFO -= twoPi }
                    let lfo = Float(0.5 + 0.5 * sin(dsp.windLFO))
                    let alpha: Float = 0.03 + 0.06 * lfo
                    dsp.windFilter = dsp.windFilter * (1.0 - alpha) + white * alpha
                    mono += dsp.windFilter * (1.5 + 1.2 * lfo) * ctrl.wind
                }
                if ctrl.fireplace > 0.001 {
                    dsp.fireFilter = dsp.fireFilter * 0.96 + white * 0.04
                    if dsp.fireCrackleRemaining == 0 && abs(white) > 0.9992 {
                        dsp.fireCrackleRemaining = Int(sampleRate * 0.006)
                    }
                    var crackle: Float = 0
                    if dsp.fireCrackleRemaining > 0 {
                        crackle = white * 0.55
                        dsp.fireCrackleRemaining -= 1
                    }
                    mono += (dsp.fireFilter * 2.4 + crackle) * ctrl.fireplace
                }
                if ctrl.swissTick > 0.001 {
                    dsp.tickSampleCounter += 1
                    if dsp.tickSampleCounter >= tickInterval {
                        dsp.tickSampleCounter = 0
                        dsp.tickBurstRemaining = Int(sampleRate * 0.012)
                    }
                    if dsp.tickBurstRemaining > 0 {
                        let env = Float(dsp.tickBurstRemaining) / Float(max(1, Int(sampleRate * 0.012)))
                        mono += white * env * 0.45 * ctrl.swissTick
                        dsp.tickBurstRemaining -= 1
                    }
                }

                var sampleL = mono
                var sampleR = mono

                if ctrl.binaural > 0.001 {
                    dsp.binauralPhaseL += binStepL
                    dsp.binauralPhaseR += binStepR
                    if dsp.binauralPhaseL >= twoPi { dsp.binauralPhaseL -= twoPi }
                    if dsp.binauralPhaseR >= twoPi { dsp.binauralPhaseR -= twoPi }
                    let amp = 0.16 * ctrl.binaural
                    sampleL += Float(sin(dsp.binauralPhaseL)) * amp
                    sampleR += Float(sin(dsp.binauralPhaseR)) * amp
                }

                let gain = dsp.smoothedVolume * 0.35
                leftPtr[i] = max(-0.9, min(0.9, sampleL * gain))
                if let rightPtr {
                    rightPtr[i] = max(-0.9, min(0.9, sampleR * gain))
                }
            }
            return noErr
        }
    }

    private func setupAndStartEngine() {
        teardownEngine()

        let engine = AVAudioEngine()
        let format = engine.outputNode.inputFormat(forBus: 0)
        let sampleRate = max(format.sampleRate, 44_100)
        // Stereo format so binaural beats (200Hz L / 240Hz R = 40Hz Gamma) work natively!
        let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) ?? format
        let renderBlock = Self.makeRenderBlock(sampleRate: sampleRate, lock: controlLock)
        let node = AVAudioSourceNode(format: renderFormat, renderBlock: renderBlock)

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: renderFormat)

        configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.currentMode != .off else { return }
                LoggingService.logInfo("Audio configuration changed — restarting ambient soundscape", category: .timer)
                self.setupAndStartEngine()
            }
        }

        do {
            try engine.start()
            self.audioEngine = engine
            self.sourceNode = node
        } catch {
            LoggingService.logError(.unknown("Audio engine failed to start: \(error.localizedDescription)"), context: "SoundService")
            teardownEngine()
        }
    }

    deinit {
        if let configChangeObserver {
            NotificationCenter.default.removeObserver(configChangeObserver)
        }
        audioEngine?.stop()
        if let sourceNode {
            audioEngine?.detach(sourceNode)
        }
    }
}
