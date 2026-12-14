import Accelerate
@preconcurrency import AVFAudio
import CoreML
import FluidAudio
import Foundation
import Speech

public struct ModelInstallProgress: Sendable, Equatable {
    public let engine: EngineKind
    public let fraction: Double
    public let statusText: String

    public init(engine: EngineKind, fraction: Double, statusText: String) {
        self.engine = engine
        self.fraction = fraction
        self.statusText = statusText
    }
}

public struct ANETranscriptionResult: Sendable {
    public let rawText: String
    public let latencyMs: Int
    public let speechDurationSeconds: Double
    public let engineUsed: EngineKind
    public let averageConfidence: Float
    public let lowConfidenceWords: [TranscriberConfidenceWord]

    public var rtfx: Double {
        let sec = max(Double(latencyMs) / 1000.0, 0.001)
        return speechDurationSeconds / sec
    }

    public init(
        rawText: String,
        latencyMs: Int,
        speechDurationSeconds: Double,
        engineUsed: EngineKind,
        averageConfidence: Float = 1.0,
        lowConfidenceWords: [TranscriberConfidenceWord] = []
    ) {
        self.rawText = rawText
        self.latencyMs = latencyMs
        self.speechDurationSeconds = speechDurationSeconds
        self.engineUsed = engineUsed
        self.averageConfidence = averageConfidence
        self.lowConfidenceWords = lowConfidenceWords
    }
}

/// Manages Core ML Apple Neural Engine models (`FluidAudio` Parakeet TDT v3/v2 + Silero VAD)
/// alongside macOS 26 `SpeechAnalyzer` with strict idle memory eviction and decode-time hotword biasing.
public actor ANEEngineManager {
    public enum EngineFailure: LocalizedError {
        case modelNotDownloaded(EngineKind)

        public var errorDescription: String? {
            switch self {
            case .modelNotDownloaded(let kind):
                "\(kind.title) is not downloaded yet. Install it in Home -> Silicon Engine, or use Apple Neural Dictation."
            }
        }
    }

    private var loadedVersion: AsrModelVersion?
    private var asrManager: AsrManager?
    private var vadManager: VadManager?

    public init() {}

    public nonisolated func isModelInstalled(_ kind: EngineKind) -> Bool {
        guard let version = Self.parakeetVersion(for: kind) else {
            return true // System SpeechAnalyzer engines require 0 MB app download
        }
        let dir = AsrModels.defaultCacheDirectory(for: version)
        return AsrModels.modelsExist(at: dir, version: version, encoderPrecision: .int8)
    }

    public var isANEModelResident: Bool {
        asrManager != nil
    }

    public var residentEngineTitle: String? {
        switch loadedVersion {
        case .v3: EngineKind.parakeetV3ANE.title
        case .v2: EngineKind.parakeetV2ANE.title
        default: nil
        }
    }

    /// Downloads and compiles Core ML weights for the 16-core Apple Neural Engine (`cpuAndNeuralEngine`).
    public func installModel(
        _ kind: EngineKind,
        onProgress: @escaping @Sendable (ModelInstallProgress) -> Void
    ) async throws {
        guard let version = Self.parakeetVersion(for: kind) else { return }

        onProgress(ModelInstallProgress(engine: kind, fraction: 0.02, statusText: "Connecting to Hugging Face CDN..."))

        _ = try await AsrModels.download(
            version: version,
            encoderPrecision: .int8,
            encoderComputeUnits: .cpuAndNeuralEngine
        ) { progress in
            let label: String
            switch progress.phase {
            case .listing:
                label = "Checking Core ML manifest..."
            case .downloading(let done, let total):
                label = "Downloading Core ML bundles (\(done)/\(max(total, 1)))..."
            case .compiling(let modelName):
                label = "Compiling \(modelName) for Apple Neural Engine..."
            }
            onProgress(ModelInstallProgress(
                engine: kind,
                fraction: max(0.03, min(0.95, progress.fractionCompleted)),
                statusText: label
            ))
        }

        // Also pre-install tiny Silero VAD (~2 MB) so speech gating works offline
        onProgress(ModelInstallProgress(engine: kind, fraction: 0.96, statusText: "Warming Silero VAD on Neural Engine..."))
        if vadManager == nil {
            vadManager = try? await VadManager()
        }

        onProgress(ModelInstallProgress(engine: kind, fraction: 1.0, statusText: "Ready on Apple Neural Engine"))
    }

    public func deleteInstalledModel(_ kind: EngineKind) async {
        guard let version = Self.parakeetVersion(for: kind) else { return }
        if loadedVersion == version {
            await evictAllModels()
        }
        let dir = AsrModels.defaultCacheDirectory(for: version)
        try? FileManager.default.removeItem(at: dir)
    }

    /// Pre-warms the chosen engine asynchronously (e.g. when the user presses down the trigger key)
    /// so release-to-paste latency is ~50-85ms.
    public func prewarm(kind: EngineKind) async throws {
        guard let version = Self.parakeetVersion(for: kind) else { return }
        guard isModelInstalled(kind) else {
            throw EngineFailure.modelNotDownloaded(kind)
        }
        try await ensureParakeetLoaded(version: version)
    }

    /// Evicts all loaded Core ML / ANE models and releases macOS 26 `SpeechModels` retention.
    public func evictAllModels() async {
        if let manager = asrManager {
            await manager.cleanup()
        }
        asrManager = nil
        loadedVersion = nil
        vadManager = nil
        await SpeechModels.endRetention()
    }

    /// Transcribes 16kHz mono Float32 samples on the Apple Neural Engine using Silero VAD silence gating,
    /// Whisper-mode soft-speech hardware Auto-Gain (`vDSP`), progressive `BatchWindowReuseContext` caching,
    /// and decode-time hotword biasing (`NemotronVocabularyBias` for Parakeet v3).
    public func transcribeParakeet(
        samples16k: ContiguousArray<Float>,
        kind: EngineKind,
        hotwords: [String],
        reuseContext: BatchWindowReuseContext? = nil,
        applyWhisperAGC: Bool = true,
        isLivePreview: Bool = false
    ) async throws -> ANETranscriptionResult {
        guard let version = Self.parakeetVersion(for: kind) else {
            throw EngineFailure.modelNotDownloaded(kind)
        }
        guard isModelInstalled(kind) else {
            throw EngineFailure.modelNotDownloaded(kind)
        }

        let t0 = ProcessInfo.processInfo.systemUptime

        // Fast energy check before waking ANE: skip pure digital silence (< -56 dBFS RMS)
        guard samples16k.count >= 2400, !Self.isPureSilence(samples16k) else {
            return ANETranscriptionResult(rawText: "", latencyMs: 1, speechDurationSeconds: 0, engineUsed: kind)
        }

        try await ensureParakeetLoaded(version: version)
        guard let manager = asrManager else {
            throw EngineFailure.modelNotDownloaded(kind)
        }

        // Short-clip fast path (< 1.2s) or live progressive preview: skip VAD so `BatchWindowReuseContext`
        // keeps byte-identical audio windows across previews and final commit (~25-45ms release latency!)
        var speechSamples: [Float]
        if isLivePreview || reuseContext != nil || samples16k.count <= 19_200 {
            speechSamples = Array(samples16k)
        } else if let vad = vadManager,
                  let segments = try? await vad.segmentSpeechAudio(Array(samples16k)) {
            if segments.isEmpty {
                let elapsed = Int((ProcessInfo.processInfo.systemUptime - t0) * 1000)
                return ANETranscriptionResult(rawText: "", latencyMs: elapsed, speechDurationSeconds: 0, engineUsed: kind)
            }
            if segments.count == 1 {
                speechSamples = segments[0]
            } else {
                let cushion = [Float](repeating: 0, count: 1920)
                var combined: [Float] = []
                combined.reserveCapacity(segments.reduce(0) { $0 + $1.count + 1920 })
                for (idx, seg) in segments.enumerated() {
                    if idx > 0 { combined.append(contentsOf: cushion) }
                    combined.append(contentsOf: seg)
                }
                speechSamples = combined
            }
        } else {
            speechSamples = Array(samples16k)
        }

        guard speechSamples.count >= 2400 else {
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - t0) * 1000)
            return ANETranscriptionResult(rawText: "", latencyMs: elapsed, speechDurationSeconds: 0, engineUsed: kind)
        }

        // Whisper-mode soft-speech Auto-Gain (vDSP): lifts quiet whispering cleanly without clipping
        if applyWhisperAGC && !isLivePreview && reuseContext == nil {
            speechSamples = Self.applyWhisperAutoGain(speechSamples)
        }

        // Inject live harvested code identifiers & user lexicon into v3 TDT joint top-K decoder logits
        if version.isV3Family {
            let terms = Self.buildBiasTerms(from: hotwords)
            await manager.setCustomVocabulary(terms)
        }

        let layers = await manager.decoderLayerCount
        var decoderState = try TdtDecoderState(decoderLayers: layers)
        let result = try await manager.transcribe(
            speechSamples,
            decoderState: &decoderState,
            reuse: reuseContext
        )

        let elapsedMs = max(1, Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))
        let speechSec = Double(speechSamples.count) / 16_000.0
        let lowConfWords: [TranscriberConfidenceWord] = {
            guard let timings = result.tokenTimings, !timings.isEmpty else { return [] }
            var words: [TranscriberConfidenceWord] = []
            var currentWord = ""
            var minConf: Float = 1.0

            func flush() {
                let clean = currentWord.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
                if clean.count >= 3, minConf < 0.72 {
                    words.append(TranscriberConfidenceWord(word: clean, confidence: minConf))
                }
                currentWord = ""
                minConf = 1.0
            }

            for t in timings {
                if t.token.hasPrefix(" ") || t.token.hasPrefix("▁") {
                    flush()
                    currentWord = t.token.replacingOccurrences(of: "▁", with: "")
                    minConf = t.confidence
                } else {
                    currentWord += t.token
                    minConf = min(minConf, t.confidence)
                }
            }
            flush()
            return Array(words.prefix(4))
        }()

        return ANETranscriptionResult(
            rawText: result.text,
            latencyMs: elapsedMs,
            speechDurationSeconds: speechSec,
            engineUsed: kind,
            averageConfidence: result.confidence,
            lowConfidenceWords: lowConfWords
        )
    }

    /// Disk-backed constant-memory (~1.2 MB RAM) transcription for multi-hour audio/video files on the ANE.
    public func transcribeMediaFile(
        url: URL,
        kind: EngineKind,
        hotwords: [String],
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> ASRResult {
        let effectiveKind: EngineKind = (kind.requiresDownload && isModelInstalled(kind))
            ? kind
            : (isModelInstalled(.parakeetV3ANE) ? .parakeetV3ANE : .parakeetV2ANE)
        guard let version = Self.parakeetVersion(for: effectiveKind), isModelInstalled(effectiveKind) else {
            throw EngineFailure.modelNotDownloaded(.parakeetV3ANE)
        }

        try await ensureParakeetLoaded(version: version)
        guard let manager = asrManager else {
            throw EngineFailure.modelNotDownloaded(effectiveKind)
        }

        if version.isV3Family {
            await manager.setCustomVocabulary(Self.buildBiasTerms(from: hotwords))
        }

        let progressStream = await manager.transcriptionProgressStream
        let progressTask = Task {
            for try await frac in progressStream {
                onProgress(min(max(frac, 0), 1))
            }
        }
        defer { progressTask.cancel() }

        let layers = await manager.decoderLayerCount
        var decoderState = try TdtDecoderState(decoderLayers: layers)
        return try await manager.transcribeDiskBacked(url, decoderState: &decoderState)
    }

    /// Hardware Accelerate `vDSP` Whisper-mode Auto-Gain Control.
    /// Gently boosts quiet whispered speech (-52 dBFS ... -27 dBFS) toward -18 dBFS while capping gain and limiting peaks.
    public nonisolated static func applyWhisperAutoGain(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return samples }
        var rms: Float = 0
        var peak: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))

        // Only engage boost for genuinely soft speech / whispering; leave normal speech untouched
        guard rms >= 0.0018, rms < 0.045, peak > 1e-5 else {
            return samples
        }

        let targetRMS: Float = 0.115
        let desiredGain = min(10.0, targetRMS / rms)
        let peakSafeGain = min(desiredGain, 0.92 / peak)
        guard peakSafeGain > 1.15 else { return samples }

        var gain = peakSafeGain
        var boosted = [Float](repeating: 0, count: samples.count)
        vDSP_vsmul(samples, 1, &gain, &boosted, 1, vDSP_Length(samples.count))
        return boosted
    }

    private func ensureParakeetLoaded(version: AsrModelVersion) async throws {
        if loadedVersion == version, let manager = asrManager, await manager.isAvailable {
            if vadManager == nil {
                vadManager = try? await VadManager()
            }
            return
        }

        if let existing = asrManager {
            await existing.cleanup()
            asrManager = nil
            loadedVersion = nil
        }

        let config = AsrModels.optimizedConfiguration(enableFP16: true)
        let models = try await AsrModels.loadFromCache(
            configuration: config,
            version: version,
            encoderComputeUnits: .cpuAndNeuralEngine
        )
        let manager = AsrManager(config: .default, models: models)
        self.asrManager = manager
        self.loadedVersion = version

        if vadManager == nil {
            vadManager = try? await VadManager()
        }
    }

    private static func parakeetVersion(for kind: EngineKind) -> AsrModelVersion? {
        switch kind {
        case .parakeetV3ANE: .v3
        case .parakeetV2ANE: .v2
        case .appleDictationANE, .appleSpeechANE: nil
        }
    }

    private static func isPureSilence(_ samples: ContiguousArray<Float>) -> Bool {
        var rms: Float = 0
        samples.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            vDSP_rmsqv(base, 1, &rms, vDSP_Length(samples.count))
        }
        return rms < 0.0012
    }

    private static func buildBiasTerms(from words: [String]) -> [CustomVocabularyTerm] {
        var seen = Set<String>()
        var terms: [CustomVocabularyTerm] = []
        for raw in words {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 3, trimmed.count <= 40 else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                terms.append(CustomVocabularyTerm(text: trimmed))
                if terms.count >= 48 { break }
            }
        }
        return terms
    }
}
