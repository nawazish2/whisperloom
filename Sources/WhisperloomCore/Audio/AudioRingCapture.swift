@preconcurrency import AVFAudio
import Foundation
import os

public struct AudioTelemetryFrame: Sendable {
    public let bands: [Float]
    public let rmsLevel: Float

    public init(bands: [Float], rmsLevel: Float) {
        self.bands = bands
        self.rmsLevel = rmsLevel
    }
}

/// Captures microphone audio on demand into a pre-reserved 16kHz mono Float32 contiguous buffer
/// for Apple Neural Engine models (Parakeet TDT / Silero VAD) while optionally streaming PCM buffers
/// to macOS 26 `SpeechAnalyzer` and driving the 120Hz `BarkSpectrumAnalyzer`.
///
/// Hardened for real-world macOS hardware transitions:
/// - Automatically recovers mid-utterance from `.AVAudioEngineConfigurationChange` (AirPods A2DP -> HFP switch,
///   Bluetooth/USB mic hot-swap, or sample-rate renegotiation) without losing previously captured audio.
/// - Gracefully falls back to system default input if a previously selected external microphone was unplugged.
public final class AudioRingCapture: @unchecked Sendable {
    public enum CaptureError: LocalizedError {
        case invalidInputDevice

        public var errorDescription: String? {
            switch self {
            case .invalidInputDevice:
                "No active microphone input device was detected."
            }
        }
    }

    private struct ActiveSessionConfig {
        let inputDeviceUID: String?
        let analyzerStreamFormat: AVAudioFormat?
        let onTelemetry: @Sendable (AudioTelemetryFrame) -> Void
        let onAnalyzerBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    }

    public static let sampleRate16k: Double = 16_000

    private let logger = Logger(subsystem: "com.whisperloom.dictation", category: "AudioCapture")
    private let spectrum = BarkSpectrumAnalyzer()
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var samples16k = ContiguousArray<Float>()
    private var configObserver: NSObjectProtocol?
    private var activeConfig: ActiveSessionConfig?
    private var rebindWorkItem: DispatchWorkItem?
    private var isCapturing = false

    public init() {}

    deinit {
        stop()
    }

    /// Starts capturing microphone audio.
    public func start(
        inputDeviceUID: String? = nil,
        analyzerStreamFormat: AVAudioFormat? = nil,
        onTelemetry: @escaping @Sendable (AudioTelemetryFrame) -> Void,
        onAnalyzerBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)? = nil
    ) throws {
        stop()
        spectrum.reset()

        let sessionConfig = ActiveSessionConfig(
            inputDeviceUID: inputDeviceUID,
            analyzerStreamFormat: analyzerStreamFormat,
            onTelemetry: onTelemetry,
            onAnalyzerBuffer: onAnalyzerBuffer
        )

        lock.lock()
        // Pre-reserve 60 seconds of 16kHz mono Float32 (~3.8 MB) so normal dictations perform zero reallocations
        samples16k.removeAll(keepingCapacity: true)
        if samples16k.capacity < 16_000 * 60 {
            samples16k.reserveCapacity(16_000 * 60)
        }
        activeConfig = sessionConfig
        isCapturing = true
        lock.unlock()

        do {
            try mountAndStartEngine(config: sessionConfig)
        } catch {
            lock.lock()
            activeConfig = nil
            isCapturing = false
            lock.unlock()
            throw error
        }
    }

    private func mountAndStartEngine(config: ActiveSessionConfig) throws {
        var audioEngine = AVAudioEngine()
        if let uid = config.inputDeviceUID, !uid.isEmpty {
            _ = AudioInputDeviceManager.bindInputDevice(uid: uid, to: audioEngine)
        }

        var inputNode = audioEngine.inputNode
        var inputFormat = inputNode.outputFormat(forBus: 0)

        // AirPods / Bluetooth HFP can briefly report 0 Hz during codec negotiation; retry once with default route
        if inputFormat.sampleRate <= 0 || inputFormat.channelCount == 0 {
            Thread.sleep(forTimeInterval: 0.08)
            audioEngine = AVAudioEngine()
            inputNode = audioEngine.inputNode
            inputFormat = inputNode.outputFormat(forBus: 0)
        }

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw CaptureError.invalidInputDevice
        }

        let format16k = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Self.sampleRate16k,
            channels: 1,
            interleaved: false
        )!

        let converter16k = AVAudioConverter(from: inputFormat, to: format16k)
        let streamConverter: AVAudioConverter?
        if let analyzerFormat = config.analyzerStreamFormat, analyzerFormat != inputFormat {
            streamConverter = AVAudioConverter(from: inputFormat, to: analyzerFormat)
        } else {
            streamConverter = nil
        }

        let spectrumRef = self.spectrum
        let onTelemetry = config.onTelemetry
        let onAnalyzerBuffer = config.onAnalyzerBuffer
        let analyzerStreamFormat = config.analyzerStreamFormat

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }

            if let channelData = buffer.floatChannelData {
                let (bands, rms) = spectrumRef.process(
                    samples: channelData[0],
                    frameCount: Int(buffer.frameLength),
                    sampleRate: Float(inputFormat.sampleRate)
                )
                onTelemetry(AudioTelemetryFrame(bands: bands, rmsLevel: rms))
            }

            // Convert to 16kHz mono Float32 for Parakeet / Silero VAD / AudioVault
            if let converter16k,
               let pcm16 = Self.convert(buffer: buffer, using: converter16k, to: format16k),
               let ptr = pcm16.floatChannelData?[0] {
                let count = Int(pcm16.frameLength)
                self.lock.lock()
                if self.samples16k.count + count <= 16_000 * 1800 {
                    self.samples16k.append(contentsOf: UnsafeBufferPointer(start: ptr, count: count))
                }
                self.lock.unlock()
            }

            // Optional streaming tap for Apple SpeechAnalyzer
            if let onAnalyzerBuffer, analyzerStreamFormat != nil {
                if let streamConverter {
                    if let converted = Self.convert(buffer: buffer, using: streamConverter, to: analyzerStreamFormat!) {
                        onAnalyzerBuffer(converted)
                    }
                } else if let copy = Self.copy(buffer: buffer) {
                    onAnalyzerBuffer(copy)
                }
            }
        }

        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: nil
        ) { [weak self] _ in
            self?.scheduleHotSwapRecovery()
        }

        lock.lock()
        if let oldObs = configObserver {
            NotificationCenter.default.removeObserver(oldObs)
        }
        self.configObserver = observer
        self.engine = audioEngine
        lock.unlock()

        audioEngine.prepare()
        try audioEngine.start()
    }

    /// Seamlessly rebuilds the `AVAudioEngine` input tap after a Bluetooth HFP switch or mic unplug/replug
    /// while preserving all 16kHz samples captured so far in the utterance.
    private func scheduleHotSwapRecovery() {
        lock.lock()
        guard isCapturing else {
            lock.unlock()
            return
        }
        rebindWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.performHotSwapRecovery()
        }
        rebindWorkItem = work
        lock.unlock()

        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.14, execute: work)
    }

    private func performHotSwapRecovery() {
        lock.lock()
        guard isCapturing, let config = activeConfig else {
            lock.unlock()
            return
        }
        let staleEngine = engine
        engine = nil
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
            configObserver = nil
        }
        lock.unlock()

        if let staleEngine {
            staleEngine.inputNode.removeTap(onBus: 0)
            staleEngine.stop()
            staleEngine.reset()
        }

        do {
            try mountAndStartEngine(config: config)
            logger.info("Recovered AVAudioEngine seamlessly after hardware configuration change")
        } catch {
            logger.error("Audio hot-swap recovery failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Stops audio capture immediately, releases the hardware microphone tap, and returns captured 16kHz mono samples.
    @discardableResult
    public func stop(releaseCapacity: Bool = false) -> ContiguousArray<Float> {
        lock.lock()
        isCapturing = false
        activeConfig = nil
        rebindWorkItem?.cancel()
        rebindWorkItem = nil
        let activeEngine = engine
        engine = nil
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
            configObserver = nil
        }
        let captured = samples16k
        samples16k.removeAll(keepingCapacity: !releaseCapacity)
        lock.unlock()

        if let activeEngine {
            activeEngine.inputNode.removeTap(onBus: 0)
            activeEngine.stop()
            activeEngine.reset()
        }
        return captured
    }

    public func currentSampleCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return samples16k.count
    }

    /// Returns a lock-safe snapshot of accumulated 16kHz samples for live progressive ANE pre-decoding.
    public func snapshotSamples16k() -> ContiguousArray<Float> {
        lock.lock()
        defer { lock.unlock() }
        return samples16k
    }

    static func convert(
        buffer: AVAudioPCMBuffer,
        using converter: AVAudioConverter,
        to targetFormat: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            return nil
        }

        var error: NSError?
        var consumed = false
        let status = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard status != .error, error == nil, outputBuffer.frameLength > 0 else {
            return nil
        }
        return outputBuffer
    }

    private static func copy(buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
            return nil
        }
        copy.frameLength = buffer.frameLength
        if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
            let channels = Int(buffer.format.channelCount)
            let byteCount = Int(buffer.frameLength) * MemoryLayout<Float>.size
            for ch in 0..<channels {
                memcpy(dst[ch], src[ch], byteCount)
            }
        }
        return copy
    }
}
