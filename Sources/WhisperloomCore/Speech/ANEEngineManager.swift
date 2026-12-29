import Accelerate
import AppKit
@preconcurrency import AVFAudio
import CoreML
import FluidAudio
import Foundation
import os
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
    public let timedWords: [TimedSpeechWord]
    public let acousticBoosterFixes: Int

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
        lowConfidenceWords: [TranscriberConfidenceWord] = [],
        timedWords: [TimedSpeechWord] = [],
        acousticBoosterFixes: Int = 0
    ) {
        self.rawText = rawText
        self.latencyMs = latencyMs
        self.speechDurationSeconds = speechDurationSeconds
        self.engineUsed = engineUsed
        self.averageConfidence = averageConfidence
        self.lowConfidenceWords = lowConfidenceWords
        self.timedWords = timedWords
        self.acousticBoosterFixes = acousticBoosterFixes
    }
}

/// Manages Core ML Apple Neural Engine models (`FluidAudio` Parakeet Ultra / TDT v3 / v2 / 110M + Silero VAD
/// + CTC 110M Acoustic Vocabulary Booster) alongside macOS 26 `SpeechAnalyzer` with strict idle eviction.
public actor ANEEngineManager {
    public enum EngineFailure: LocalizedError {
        case modelNotDownloaded(EngineKind)

        public var errorDescription: String? {
            switch self {
            case .modelNotDownloaded(let kind):
                "\(kind.title) is not downloaded yet. Install it in Settings -> Speech Model, or use Apple Neural Dictation."
            }
        }
    }

    private var loadedVersion: AsrModelVersion?
    private var asrManager: AsrManager?
    private var vadManager: VadManager?
    private var ctcModels: CtcModels?
    private var boostingCache: (terms: [String], session: VocabularyBoostingSession)?

    public init() {}

    public nonisolated func isModelInstalled(_ kind: EngineKind) -> Bool {
        guard let version = Self.parakeetVersion(for: kind) else {
            return true
        }
        let dir = AsrModels.defaultCacheDirectory(for: version)
        if AsrModels.modelsExist(at: dir, version: version, encoderPrecision: .int8) {
            return true
        }
        return Self.hasCompleteLocalBundle(at: dir, version: version)
    }

    private nonisolated static func hasCompleteLocalBundle(at dir: URL, version: AsrModelVersion) -> Bool {
        let fm = FileManager.default
        func exists(_ name: String) -> Bool {
            fm.fileExists(atPath: dir.appendingPathComponent(name).path)
        }
        guard exists("Preprocessor.mlmodelc"),
              exists("Decoder.mlmodelc"),
              exists("parakeet_vocab.json") else {
            return false
        }
        let hasJoint = version.isV3Family ? exists("JointDecisionv3.mlmodelc") : exists("JointDecision.mlmodelc")
        guard hasJoint else { return false }
        if version.hasFusedEncoder {
            return true
        }
        return exists("Encoder_v2.mlmodelc") || exists("Encoder.mlmodelc")
    }

    public nonisolated var isAcousticBoosterInstalled: Bool {
        CtcModels.modelsExist(at: CtcModels.defaultCacheDirectory(for: .ctc110m))
    }

    public var isANEModelResident: Bool {
        asrManager != nil
    }

    public var residentEngineTitle: String? {
        switch loadedVersion {
        case .ultra: EngineKind.parakeetUltraANE.title
        case .v3: EngineKind.parakeetV3ANE.title
        case .v2: EngineKind.parakeetV2ANE.title
        case .tdtCtc110m: EngineKind.parakeet110mANE.title
        default: nil
        }
    }

    /// Downloads and compiles Core ML weights for the 16-core Apple Neural Engine (`cpuAndNeuralEngine`).
    /// Throttles progress callbacks to ~12 Hz so URLSession chunks never spam `@MainActor` or spike CPU.
    public func installModel(
        _ kind: EngineKind,
        onProgress: @escaping @Sendable (ModelInstallProgress) -> Void
    ) async throws {
        guard let version = Self.parakeetVersion(for: kind) else { return }

        onProgress(ModelInstallProgress(engine: kind, fraction: 0.02, statusText: "Connecting to Hugging Face CDN..."))

        let throttleLock = OSAllocatedUnfairLock<(time: TimeInterval, fraction: Double, label: String)>(
            initialState: (0, -1, "")
        )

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
            let frac = max(0.03, min(0.88, progress.fractionCompleted * 0.88))
            let now = ProcessInfo.processInfo.systemUptime
            let shouldEmit = throttleLock.withLock { state -> Bool in
                let timeDelta = now - state.time
                let fracDelta = abs(frac - state.fraction)
                let labelChanged = label != state.label
                if labelChanged || timeDelta >= 0.08 || fracDelta >= 0.015 {
                    state = (now, frac, label)
                    return true
                }
                return false
            }
            if shouldEmit {
                onProgress(ModelInstallProgress(engine: kind, fraction: frac, statusText: label))
            }
        }

        // Optional CTC 110M acoustic phrase booster (failure never blocks core model usability)
        if !isAcousticBoosterInstalled {
            onProgress(ModelInstallProgress(engine: kind, fraction: 0.90, statusText: "Installing acoustic phrase booster (CTC 110M)..."))
            _ = try? await CtcModels.download(variant: .ctc110m)
        }

        // Tiny Silero VAD (~2 MB) so speech gating works offline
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

    public func prewarm(kind: EngineKind) async throws {
        guard let version = Self.parakeetVersion(for: kind) else { return }
        guard isModelInstalled(kind) else {
            throw EngineFailure.modelNotDownloaded(kind)
        }
        try await ensureParakeetLoaded(version: version)
    }

    /// Evicts all loaded Core ML / ANE models, CTC booster weights, and macOS 26 `SpeechModels` retention.
    public func evictAllModels() async {
        if let manager = asrManager {
            await manager.cleanup()
        }
        asrManager = nil
        loadedVersion = nil
        vadManager = nil
        ctcModels = nil
        boostingCache = nil
        await SpeechModels.endRetention()
    }

    /// Transcribes 16kHz mono Float32 samples on the Apple Neural Engine using Silero VAD silence gating,
    /// Whisper-mode soft-speech hardware Auto-Gain (`vDSP`), progressive `BatchWindowReuseContext` caching,
    /// TDT joint vocabulary biasing, and optional CTC 110M acoustic phrase rescoring.
    public func transcribeParakeet(
        samples16k: ContiguousArray<Float>,
        kind: EngineKind,
        hotwords: [String],
        reuseContext: BatchWindowReuseContext? = nil,
        applyWhisperAGC: Bool = true,
        useAcousticBooster: Bool = true,
        isLivePreview: Bool = false
    ) async throws -> ANETranscriptionResult {
        guard let version = Self.parakeetVersion(for: kind) else {
            throw EngineFailure.modelNotDownloaded(kind)
        }
        guard isModelInstalled(kind) else {
            throw EngineFailure.modelNotDownloaded(kind)
        }

        let t0 = ProcessInfo.processInfo.systemUptime

        guard samples16k.count >= 2400, !Self.isPureSilence(samples16k) else {
            return ANETranscriptionResult(rawText: "", latencyMs: 1, speechDurationSeconds: 0, engineUsed: kind)
        }

        try await ensureParakeetLoaded(version: version)
        guard let manager = asrManager else {
            throw EngineFailure.modelNotDownloaded(kind)
        }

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

        if applyWhisperAGC && !isLivePreview && reuseContext == nil {
            speechSamples = Self.applyWhisperAutoGain(speechSamples)
        }

        let normalizedHotwords = Self.normalizeHotwords(hotwords)
        if version.isV3Family {
            let terms = normalizedHotwords.prefix(48).map { CustomVocabularyTerm(text: $0) }
            await manager.setCustomVocabulary(terms)
        }

        let layers = await manager.decoderLayerCount
        var decoderState = try TdtDecoderState(decoderLayers: layers)
        let result = try await manager.transcribe(
            speechSamples,
            decoderState: &decoderState,
            reuse: reuseContext
        )

        var finalText = result.text
        var boosterFixes = 0

        // Acoustic CTC Vocabulary Boosting (FluidAudio 0.18.7 dictation-precision thresholds)
        if !isLivePreview,
           useAcousticBooster,
           !normalizedHotwords.isEmpty,
           let tokenTimings = result.tokenTimings,
           !tokenTimings.isEmpty,
           let session = await ensureBoostingSession(for: normalizedHotwords),
           let rescored = await session.rescore(text: result.text, tokenTimings: tokenTimings, audioSamples: speechSamples),
           rescored.wasModified {
            finalText = rescored.text
            boosterFixes = rescored.replacements.filter(\.shouldReplace).count
        }

        let elapsedMs = max(1, Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))
        let speechSec = Double(speechSamples.count) / 16_000.0
        let timedWords = Self.extractTimedWords(from: result.tokenTimings ?? [])
        let lowConfWords = timedWords
            .filter {
                let clean = $0.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
                return clean.count >= 3 && $0.confidence < 0.72
            }
            .prefix(4)
            .map { TranscriberConfidenceWord(word: $0.text.trimmingCharacters(in: .punctuationCharacters), confidence: $0.confidence) }

        return ANETranscriptionResult(
            rawText: finalText,
            latencyMs: elapsedMs,
            speechDurationSeconds: speechSec,
            engineUsed: kind,
            averageConfidence: result.confidence,
            lowConfidenceWords: Array(lowConfWords),
            timedWords: timedWords,
            acousticBoosterFixes: boosterFixes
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
            : (isModelInstalled(.parakeetUltraANE) ? .parakeetUltraANE
               : (isModelInstalled(.parakeetV3ANE) ? .parakeetV3ANE
                  : (isModelInstalled(.parakeetV2ANE) ? .parakeetV2ANE : .parakeet110mANE)))
        guard let version = Self.parakeetVersion(for: effectiveKind), isModelInstalled(effectiveKind) else {
            throw EngineFailure.modelNotDownloaded(.parakeetUltraANE)
        }

        try await ensureParakeetLoaded(version: version)
        guard let manager = asrManager else {
            throw EngineFailure.modelNotDownloaded(effectiveKind)
        }

        if version.isV3Family {
            let terms = Self.normalizeHotwords(hotwords).prefix(48).map { CustomVocabularyTerm(text: $0) }
            await manager.setCustomVocabulary(terms)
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

    public nonisolated static func applyWhisperAutoGain(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return samples }
        var rms: Float = 0
        var peak: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))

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
        let cacheDir = AsrModels.defaultCacheDirectory(for: version)
        let models: AsrModels
        if let localInt8 = try? AsrModels.loadLocal(
            from: cacheDir,
            version: version,
            configuration: config,
            encoderPrecision: .int8,
            encoderComputeUnits: .cpuAndNeuralEngine
        ) {
            models = localInt8
        } else if let localDefault = try? AsrModels.loadLocal(
            from: cacheDir,
            version: version,
            configuration: config,
            encoderComputeUnits: .cpuAndNeuralEngine
        ) {
            models = localDefault
        } else {
            models = try await AsrModels.loadFromCache(
                configuration: config,
                version: version,
                encoderComputeUnits: .cpuAndNeuralEngine
            )
        }
        let manager = AsrManager(config: .default, models: models)
        self.asrManager = manager
        self.loadedVersion = version

        if vadManager == nil {
            vadManager = try? await VadManager()
        }
    }

    private func ensureBoostingSession(for terms: [String]) async -> VocabularyBoostingSession? {
        guard !terms.isEmpty, isAcousticBoosterInstalled else { return nil }
        if ctcModels == nil {
            let dir = CtcModels.defaultCacheDirectory(for: .ctc110m)
            ctcModels = try? await CtcModels.loadDirect(from: dir, variant: .ctc110m)
        }
        guard let ctcModels else { return nil }
        if let boostingCache, boostingCache.terms == terms {
            return boostingCache.session
        }
        let context = CustomVocabularyContext(
            terms: terms.map { CustomVocabularyTerm(text: $0) },
            minSimilarity: 0.68
        )
        // Dictation-precision thresholds from FluidAudio 0.18.7 (#967): acoustics-only win, minSimilarity 0.70
        let thresholds = VocabularyBoostingSession.Thresholds(cbw: 0, minSimilarity: 0.70)
        guard let session = try? await VocabularyBoostingSession(
            vocabulary: context,
            ctcModels: ctcModels,
            config: VocabularyBoostingSession.itnDefaultConfig,
            thresholds: thresholds
        ) else {
            return nil
        }
        boostingCache = (terms, session)
        return session
    }

    private static func parakeetVersion(for kind: EngineKind) -> AsrModelVersion? {
        switch kind {
        case .parakeetUltraANE: .ultra
        case .parakeetV3ANE: .v3
        case .parakeetV2ANE: .v2
        case .parakeet110mANE: .tdtCtc110m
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

    private static func normalizeHotwords(_ words: [String]) -> [String] {
        var seen = Set<String>()
        var terms: [String] = []
        for raw in words {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 4, trimmed.count <= 40 else { continue }
            // Multi-word phrases containing short all-caps acronyms (e.g. "Silero VAD", "Core ML")
            // fragment SentencePiece trie boosting into single letters ("V Ad"); let deterministic lexicon resolve those cleanly.
            let parts = trimmed.split(separator: " ")
            if parts.count > 1 && parts.contains(where: { $0.count <= 3 && $0.allSatisfy(\.isUppercase) }) {
                continue
            }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                terms.append(trimmed)
                if terms.count >= 96 { break }
            }
        }
        return terms
    }

    /// Merges SentencePiece tokens (`▁` or leading space starts a word) into timed words with averaged confidence.
    public nonisolated static func extractTimedWords(from tokens: [TokenTiming]) -> [TimedSpeechWord] {
        var words: [TimedSpeechWord] = []
        var text = ""
        var start: TimeInterval = 0
        var end: TimeInterval = 0
        var confSum: Float = 0
        var confCount = 0

        func flush() {
            guard !text.isEmpty, confCount > 0 else { return }
            words.append(TimedSpeechWord(
                text: text,
                startTime: start,
                endTime: end,
                confidence: confSum / Float(confCount)
            ))
            text = ""
            confSum = 0
            confCount = 0
        }

        for token in tokens {
            if token.token.hasPrefix("▁") || token.token.hasPrefix(" ") {
                flush()
                text = token.token.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "▁", with: "")
                start = token.startTime
                confSum = token.confidence
                confCount = 1
            } else {
                if text.isEmpty { start = token.startTime }
                text += token.token
                confSum += token.confidence
                confCount += 1
            }
            end = token.endTime
        }
        flush()
        return words
    }
}
