@preconcurrency import AVFAudio
import Foundation
import Speech

/// Live streaming session backed by macOS 26 `SpeechAnalyzer` (`DictationTranscriber` or `SpeechTranscriber`).
/// Zero model download required; executes inside Apple's system speech daemon on the Neural Engine.
public final class AppleSystemSpeechRunner: @unchecked Sendable {
    public enum RunnerError: LocalizedError {
        case incompatibleFormat
        case unsupportedLocale

        public var errorDescription: String? {
            switch self {
            case .incompatibleFormat:
                "Could not negotiate an audio format for macOS 26 SpeechAnalyzer."
            case .unsupportedLocale:
                "On-device speech assets are unavailable for the selected language."
            }
        }
    }

    public let analyzerFormat: AVAudioFormat
    private let analyzer: SpeechAnalyzer
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let resultTask: Task<String, Error>

    private init(
        analyzerFormat: AVAudioFormat,
        analyzer: SpeechAnalyzer,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        resultTask: Task<String, Error>
    ) {
        self.analyzerFormat = analyzerFormat
        self.analyzer = analyzer
        self.continuation = continuation
        self.resultTask = resultTask
    }

    public static func start(
        useDictationPunctuation: Bool,
        locale: Locale,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> AppleSystemSpeechRunner {
        if useDictationPunctuation {
            let resolved = await DictationTranscriber.supportedLocale(equivalentTo: locale) ?? Locale(identifier: "en_US")
            let transcriber = DictationTranscriber(
                locale: resolved,
                contentHints: [],
                transcriptionOptions: [.punctuation],
                reportingOptions: [.volatileResults],
                attributeOptions: []
            )
            try await ensureInstalled(modules: [transcriber])
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                throw RunnerError.incompatibleFormat
            }
            let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(64))
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.prepareToAnalyze(in: format)

            let task = Task<String, Error> {
                var finalized = ""
                var volatile = ""
                for try await item in transcriber.results {
                    let chunk = String(item.text.characters)
                    if item.isFinal {
                        finalized += chunk
                        volatile = ""
                    } else {
                        volatile = chunk
                    }
                    onPartial(finalized + volatile)
                }
                return finalized.isEmpty ? volatile : (volatile.isEmpty ? finalized : finalized + volatile)
            }

            try await analyzer.start(inputSequence: stream)
            return AppleSystemSpeechRunner(analyzerFormat: format, analyzer: analyzer, continuation: cont, resultTask: task)
        } else {
            let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale) ?? Locale(identifier: "en_US")
            let transcriber = SpeechTranscriber(
                locale: resolved,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults],
                attributeOptions: []
            )
            try await ensureInstalled(modules: [transcriber])
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                throw RunnerError.incompatibleFormat
            }
            let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(64))
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.prepareToAnalyze(in: format)

            let task = Task<String, Error> {
                var finalized = ""
                var volatile = ""
                for try await item in transcriber.results {
                    let chunk = String(item.text.characters)
                    if item.isFinal {
                        finalized += chunk
                        volatile = ""
                    } else {
                        volatile = chunk
                    }
                    onPartial(finalized + volatile)
                }
                return finalized.isEmpty ? volatile : (volatile.isEmpty ? finalized : finalized + volatile)
            }

            try await analyzer.start(inputSequence: stream)
            return AppleSystemSpeechRunner(analyzerFormat: format, analyzer: analyzer, continuation: cont, resultTask: task)
        }
    }

    public func feed(_ buffer: AVAudioPCMBuffer) {
        continuation.yield(AnalyzerInput(buffer: buffer))
    }

    public func finish() async throws -> String {
        continuation.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        return try await resultTask.value
    }

    public func cancel() async {
        continuation.finish()
        await analyzer.cancelAndFinishNow()
        resultTask.cancel()
    }

    /// Batch helper to transcribe an existing 16kHz Float32 sample array using `SpeechAnalyzer`
    /// (used for fallback re-transcription or Meeting chunks when Parakeet is not yet installed).
    public static func transcribeSamples16k(
        _ samples: ContiguousArray<Float>,
        locale: Locale = Locale(identifier: "en_US")
    ) async throws -> String {
        guard samples.count >= 1600 else { return "" }
        let runner = try await start(useDictationPunctuation: true, locale: locale) { _ in }
        guard let srcFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        ),
        let pcm = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: AVAudioFrameCount(samples.count)) else {
            await runner.cancel()
            return ""
        }
        pcm.frameLength = AVAudioFrameCount(samples.count)
        if let dst = pcm.floatChannelData?[0] {
            samples.withUnsafeBufferPointer { ptr in
                if let base = ptr.baseAddress {
                    memcpy(dst, base, samples.count * MemoryLayout<Float>.size)
                }
            }
        }
        if srcFormat == runner.analyzerFormat {
            runner.feed(pcm)
        } else if let converter = AVAudioConverter(from: srcFormat, to: runner.analyzerFormat),
                  let converted = AudioRingCapture.convert(buffer: pcm, using: converter, to: runner.analyzerFormat) {
            runner.feed(converted)
        }
        return try await runner.finish()
    }

    private static func ensureInstalled(modules: [any SpeechModule]) async throws {
        let status = await AssetInventory.status(forModules: modules)
        switch status {
        case .installed:
            return
        case .supported, .downloading:
            if let req = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                try await req.downloadAndInstall()
            }
        case .unsupported:
            throw RunnerError.unsupportedLocale
        @unknown default:
            return
        }
    }
}
