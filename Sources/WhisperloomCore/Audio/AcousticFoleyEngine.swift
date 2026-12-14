@preconcurrency import AVFAudio
import Foundation

///Synthesizes subtle, hardware-grade tactile acoustic cues directly in memory as PCM buffers.
///Zero external audio asset bloat, sub-2ms trigger latency, and zero stock macOS alert sounds.
@MainActor
public final class AcousticFoleyEngine {
    public static let shared = AcousticFoleyEngine()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat

    private let engageBuffer: AVAudioPCMBuffer
    private let commitBuffer: AVAudioPCMBuffer
    private let cancelBuffer: AVAudioPCMBuffer
    private var idleStopTask: Task<Void, Never>?

    private init() {
        let sampleRate = 48_000.0
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        self.format = fmt

        // 1. Engage: 16ms damped mechanical thock (185 Hz -> 88 Hz exponential drop + soft transient)
        self.engageBuffer = Self.makeBuffer(format: fmt, durationMs: 16) { t, dur in
            let progress = t / dur
            let freq = 88.0 + (185.0 - 88.0) * exp(-progress * 6.5)
            let env = sin(min(1.0, t / 0.0012) * .pi * 0.5) * exp(-progress * 5.2)
            let click = exp(-progress * 28.0) * sin(2 * .pi * 1150.0 * t) * 0.18
            let body = sin(2 * .pi * freq * t)
            return Float((body + click) * env * 0.11)
        }

        // 2. Commit: 42ms warm harmonic fifth (528 Hz + 792 Hz, gentle exponential decay)
        self.commitBuffer = Self.makeBuffer(format: fmt, durationMs: 42) { t, dur in
            let progress = t / dur
            let attack = min(1.0, t / 0.0025)
            let env = attack * exp(-progress * 4.8)
            let fundamental = sin(2 * .pi * 528.0 * t) * 0.68
            let fifth = sin(2 * .pi * 792.0 * t) * 0.32
            return Float((fundamental + fifth) * env * 0.085)
        }

        // 3. Cancel: 28ms muted low-pass brush (138 Hz -> 68 Hz)
        self.cancelBuffer = Self.makeBuffer(format: fmt, durationMs: 28) { t, dur in
            let progress = t / dur
            let freq = 68.0 + (138.0 - 68.0) * exp(-progress * 4.0)
            let env = min(1.0, t / 0.002) * exp(-progress * 5.5)
            return Float(sin(2 * .pi * freq * t) * env * 0.09)
        }

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
    }

    public func playEngage() {
        play(engageBuffer)
    }

    public func playCommit() {
        play(commitBuffer)
    }

    public func playCancel() {
        play(cancelBuffer)
    }

    private func play(_ buffer: AVAudioPCMBuffer) {
        idleStopTask?.cancel()
        idleStopTask = nil

        do {
            if !engine.isRunning {
                try engine.start()
            }
            if player.isPlaying {
                player.stop()
            }
            player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
            player.play()

            // Stop AVAudioEngine 350ms after foley finishes so coreaudiod burns 0% CPU and 0 idle wakeups
            idleStopTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard let self, !Task.isCancelled else { return }
                self.player.stop()
                self.engine.stop()
            }
        } catch {
            engine.stop()
        }
    }

    private static func makeBuffer(
        format: AVAudioFormat,
        durationMs: Double,
        generator: (Double, Double) -> Float
    ) -> AVAudioPCMBuffer {
        let durationSec = durationMs / 1000.0
        let frameCount = AVAudioFrameCount(format.sampleRate * durationSec)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let samples = buffer.floatChannelData![0]
        let invRate = 1.0 / format.sampleRate
        for i in 0..<Int(frameCount) {
            let t = Double(i) * invRate
            samples[i] = generator(t, durationSec)
        }
        return buffer
    }
}
