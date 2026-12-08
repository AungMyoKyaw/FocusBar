import Foundation
import AppKit
import AVFoundation
import os

@MainActor
final class SoundService {
    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var currentMode: AmbientSoundMode = .off
    private var currentVolume: Float = 0.35
    nonisolated(unsafe) private var configChangeObserver: NSObjectProtocol?

    private struct ControlState: Sendable {
        var mode: AmbientSoundMode = .off
        var targetVolume: Float = 0.35
    }

    /// Render-thread-only DSP state; never touched outside the AVAudioSourceNode render callback.
    private final class RenderDSPState: @unchecked Sendable {
        var brownLast: Float = 0
        var rainFilter: Float = 0
        var tickSampleCounter: Int = 0
        var tickBurstRemaining: Int = 0
        var seed: UInt64 = 0x5DEECE66D
        var smoothedVolume: Float = 0
        var activeMode: AmbientSoundMode = .off
    }

    private let controlLock = OSAllocatedUnfairLock(initialState: ControlState())

    func playChime(_ sound: ChimeSound, volume: Float = 0.7) {
        guard let name = sound.systemSoundName else { return }
        guard let nsSound = NSSound(named: NSSound.Name(name)) else {
            NSSound.beep()
            return
        }
        nsSound.volume = min(max(volume, 0), 1)
        nsSound.play()
    }

    func startAmbient(mode: AmbientSoundMode, volume: Float) {
        let clampedVolume = min(max(volume, 0), 1)
        currentVolume = clampedVolume
        controlLock.withLock { state in
            state.mode = mode
            state.targetVolume = clampedVolume
        }

        if mode == .off {
            stopAmbient()
            return
        }

        if currentMode != .off && audioEngine?.isRunning == true {
            currentMode = mode
            return
        }

        currentMode = mode
        setupAndStartEngine()
    }

    func updateAmbientVolume(_ volume: Float) {
        let clampedVolume = min(max(volume, 0), 1)
        currentVolume = clampedVolume
        controlLock.withLock { state in
            state.targetVolume = clampedVolume
        }
    }

    func stopAmbient() {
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

    private func setupAndStartEngine() {
        teardownEngine()

        let engine = AVAudioEngine()
        let format = engine.outputNode.inputFormat(forBus: 0)
        let sampleRate = max(format.sampleRate, 44_100)
        let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) ?? format
        let lock = controlLock
        let dsp = RenderDSPState()
        dsp.activeMode = currentMode

        let node = AVAudioSourceNode(format: renderFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let control = lock.withLockIfAvailable { $0 }
            if let control {
                dsp.activeMode = control.mode
            }
            let targetVol = control?.targetVolume ?? dsp.smoothedVolume

            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            let tickInterval = Int(sampleRate)
            let mode = dsp.activeMode
            let rampCoeff: Float = 0.002

            for buffer in ablPointer {
                guard let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for i in 0..<frames {
                    dsp.smoothedVolume += (targetVol - dsp.smoothedVolume) * rampCoeff
                    dsp.seed = dsp.seed &* 6364136223846793005 &+ 1442695040888963407
                    let white = Float(Int32(truncatingIfNeeded: dsp.seed >> 32)) / Float(Int32.max)
                    var sample: Float = 0

                    switch mode {
                    case .off:
                        sample = 0
                    case .brownNoise:
                        dsp.brownLast = (dsp.brownLast + (0.02 * white)) / 1.02
                        sample = dsp.brownLast * 3.2
                    case .rain:
                        dsp.rainFilter = dsp.rainFilter * 0.88 + white * 0.12
                        let droplet = (abs(white) > 0.996) ? white * 0.35 : 0
                        sample = dsp.rainFilter * 1.4 + droplet
                    case .swissTick:
                        dsp.tickSampleCounter += 1
                        if dsp.tickSampleCounter >= tickInterval {
                            dsp.tickSampleCounter = 0
                            dsp.tickBurstRemaining = Int(sampleRate * 0.012)
                        }
                        if dsp.tickBurstRemaining > 0 {
                            let env = Float(dsp.tickBurstRemaining) / Float(max(1, Int(sampleRate * 0.012)))
                            sample = white * env * 0.45
                            dsp.tickBurstRemaining -= 1
                        } else {
                            sample = 0
                        }
                    }

                    ptr[i] = max(-0.9, min(0.9, sample * dsp.smoothedVolume * 0.35))
                }
            }
            return noErr
        }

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
    }
}
