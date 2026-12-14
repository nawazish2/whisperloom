import Foundation

public struct TranscriberConfidenceWord: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var word: String
    public var confidence: Float

    public init(id: UUID = UUID(), word: String, confidence: Float) {
        self.id = id
        self.word = word
        self.confidence = confidence
    }
}

public struct TranscriberOutput: Sendable {
    public let text: String
    public let latencyMs: Int
    public let averageConfidence: Float
    public let lowConfidenceWords: [TranscriberConfidenceWord]
    public let engineUsed: EngineKind

    public init(
        text: String,
        latencyMs: Int,
        averageConfidence: Float = 1.0,
        lowConfidenceWords: [TranscriberConfidenceWord] = [],
        engineUsed: EngineKind
    ) {
        self.text = text
        self.latencyMs = latencyMs
        self.averageConfidence = averageConfidence
        self.lowConfidenceWords = lowConfidenceWords
        self.engineUsed = engineUsed
    }
}

/// Core swappable transcription abstraction (Spec Section 2).
/// Supports Parakeet TDT (FluidAudio ANE), macOS 26 SpeechAnalyzer, and future WhisperKit/MLX engines
/// without coupling the UI, audio capture, or learning loop to a single model.
public protocol Transcriber: Sendable {
    var engineKind: EngineKind { get }
    var isInstalled: Bool { get }
    func prewarm() async throws
    func transcribe(
        samples16k: ContiguousArray<Float>,
        hotwords: [String],
        applyWhisperAGC: Bool
    ) async throws -> TranscriberOutput
    func unload() async
}

/// Parakeet TDT (v2/v3) Apple Neural Engine implementation of `Transcriber`.
public final class ParakeetANETranscriber: Transcriber {
    public let engineKind: EngineKind
    private let manager: ANEEngineManager

    public init(engineKind: EngineKind = .parakeetV3ANE, manager: ANEEngineManager) {
        self.engineKind = engineKind
        self.manager = manager
    }

    public var isInstalled: Bool {
        manager.isModelInstalled(engineKind)
    }

    public func prewarm() async throws {
        try await manager.prewarm(kind: engineKind)
    }

    public func transcribe(
        samples16k: ContiguousArray<Float>,
        hotwords: [String],
        applyWhisperAGC: Bool
    ) async throws -> TranscriberOutput {
        let res = try await manager.transcribeParakeet(
            samples16k: samples16k,
            kind: engineKind,
            hotwords: hotwords,
            reuseContext: nil,
            applyWhisperAGC: applyWhisperAGC,
            isLivePreview: false
        )
        return TranscriberOutput(
            text: res.rawText,
            latencyMs: res.latencyMs,
            averageConfidence: res.averageConfidence,
            lowConfidenceWords: res.lowConfidenceWords,
            engineUsed: engineKind
        )
    }

    public func unload() async {
        await manager.evictAllModels()
    }
}

/// Built-in macOS 26 `SpeechAnalyzer` implementation of `Transcriber`.
public final class AppleSpeechTranscriberAdapter: Transcriber {
    public let engineKind: EngineKind
    public let locale: Locale

    public init(engineKind: EngineKind = .appleDictationANE, locale: Locale = Locale(identifier: "en_US")) {
        self.engineKind = engineKind
        self.locale = locale
    }

    public var isInstalled: Bool { true }

    public func prewarm() async throws {}

    public func transcribe(
        samples16k: ContiguousArray<Float>,
        hotwords: [String],
        applyWhisperAGC: Bool
    ) async throws -> TranscriberOutput {
        let t0 = ProcessInfo.processInfo.systemUptime
        let text = try await AppleSystemSpeechRunner.transcribeSamples16k(samples16k, locale: locale)
        let ms = max(1, Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))
        return TranscriberOutput(
            text: text,
            latencyMs: ms,
            averageConfidence: 0.92,
            lowConfidenceWords: [],
            engineUsed: engineKind
        )
    }

    public func unload() async {}
}
