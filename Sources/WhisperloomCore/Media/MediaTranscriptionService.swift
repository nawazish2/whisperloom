import FluidAudio
import Foundation
import FoundationModels
import Observation

public struct TimestampedSubtitleBlock: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var index: Int
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var text: String

    public init(id: UUID = UUID(), index: Int, startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.id = id
        self.index = index
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

public struct TranscribedMediaResult: Identifiable, Sendable {
    public let id: UUID
    public let fileName: String
    public let sourceURL: URL
    public let durationSeconds: TimeInterval
    public let processingSeconds: TimeInterval
    public let fullText: String
    public let blocks: [TimestampedSubtitleBlock]
    public let summary: String
    public let rtfx: Double

    public var markdownExport: String {
        var lines: [String] = ["# \(fileName)", ""]
        if !summary.isEmpty {
            lines.append("## Summary")
            lines.append(summary)
            lines.append("")
        }
        lines.append("## Transcript")
        if blocks.isEmpty {
            lines.append(fullText)
        } else {
            for block in blocks {
                lines.append("**[\(Self.formatShortTime(block.startTime))]** \(block.text)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public var srtExport: String {
        Self.renderSRT(blocks: blocks)
    }

    public static func renderSRT(blocks: [TimestampedSubtitleBlock]) -> String {
        blocks.map { block in
            """
            \(block.index)
            \(formatSRTTime(block.startTime)) --> \(formatSRTTime(block.endTime))
            \(block.text)
            """
        }.joined(separator: "\n\n")
    }

    public static func formatSRTTime(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let totalMs = Int(round(clamped * 1000))
        let hours = totalMs / 3_600_000
        let mins = (totalMs % 3_600_000) / 60_000
        let secs = (totalMs % 60_000) / 1000
        let ms = totalMs % 1000
        return String(format: "%02d:%02d:%02d,%03d", hours, mins, secs, ms)
    }

    public static func formatShortTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

@Generable
struct MediaFileSummarySchema {
    @Guide(description: "Concise 2-4 sentence summary capturing the key topics and takeaways of the audio recording.")
    var summary: String
}

/// Constant-memory (~1.2 MB RAM) disk-backed audio/video transcription studio powered by Parakeet TDT on the Apple Neural Engine.
@Observable
@MainActor
public final class MediaTranscriptionService {
    public private(set) var isTranscribing = false
    public private(set) var progress: Double = 0
    public private(set) var activeFileName: String = ""
    public private(set) var errorMessage: String?
    public private(set) var results: [TranscribedMediaResult] = []

    private let aneEngine: ANEEngineManager
    private let intelligence = TranscriptIntelligenceEngine()

    public init(aneEngine: ANEEngineManager) {
        self.aneEngine = aneEngine
    }

    public func transcribeFile(
        url: URL,
        preferredEngine: EngineKind,
        vocabulary: [VocabularyEntry]
    ) async {
        guard !isTranscribing else { return }
        isTranscribing = true
        progress = 0.02
        activeFileName = url.lastPathComponent
        errorMessage = nil

        defer {
            isTranscribing = false
            progress = 0
            activeFileName = ""
        }

        let t0 = ProcessInfo.processInfo.systemUptime
        let hotwords = vocabulary.map(\.replacement)

        do {
            let asr = try await aneEngine.transcribeMediaFile(
                url: url,
                kind: preferredEngine,
                hotwords: hotwords
            ) { [weak self] frac in
                Task { @MainActor [weak self] in
                    self?.progress = max(0.03, min(0.95, frac))
                }
            }

            let cleanedFull = intelligence.deterministicStage(raw: asr.text, vocabulary: vocabulary)
            let blocks = Self.groupIntoSubtitleBlocks(
                tokenTimings: asr.tokenTimings ?? [],
                fallbackText: cleanedFull,
                duration: asr.duration,
                vocabulary: vocabulary,
                intelligence: intelligence
            )

            var summaryText = ""
            if TranscriptIntelligenceEngine.isAppleIntelligenceReady, cleanedFull.count >= 120 {
                progress = 0.97
                let snippet = String(cleanedFull.prefix(12_000))
                if let res = try? await LanguageModelSession(
                    instructions: "Summarize this audio transcript concisely in 2-4 clear sentences."
                ).respond(to: snippet, generating: MediaFileSummarySchema.self) {
                    summaryText = res.content.summary
                }
            }

            let elapsed = max(0.05, ProcessInfo.processInfo.systemUptime - t0)
            let item = TranscribedMediaResult(
                id: UUID(),
                fileName: url.lastPathComponent,
                sourceURL: url,
                durationSeconds: asr.duration,
                processingSeconds: elapsed,
                fullText: cleanedFull,
                blocks: blocks,
                summary: summaryText,
                rtfx: asr.duration / elapsed
            )
            results.insert(item, at: 0)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public nonisolated static func groupIntoSubtitleBlocks(
        tokenTimings: [TokenTiming],
        fallbackText: String,
        duration: TimeInterval,
        vocabulary: [VocabularyEntry],
        intelligence: TranscriptIntelligenceEngine
    ) -> [TimestampedSubtitleBlock] {
        let wordTimings = buildWordTimings(from: tokenTimings)
        guard !wordTimings.isEmpty else {
            guard !fallbackText.isEmpty else { return [] }
            return [TimestampedSubtitleBlock(index: 1, startTime: 0, endTime: max(1, duration), text: fallbackText)]
        }

        var blocks: [TimestampedSubtitleBlock] = []
        var currentWords: [String] = []
        var blockStart = wordTimings[0].startTime
        var blockEnd = wordTimings[0].endTime

        for wt in wordTimings {
            let word = wt.word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { continue }

            let gap = wt.startTime - blockEnd
            let span = wt.endTime - blockStart
            let endsSentence = currentWords.last?.last.map { ".!?".contains($0) } ?? false

            if !currentWords.isEmpty && (gap > 1.1 || span > 7.0 || (currentWords.count >= 12 && endsSentence)) {
                let rawBlock = currentWords.joined(separator: " ")
                let clean = intelligence.deterministicStage(raw: rawBlock, vocabulary: vocabulary)
                if !clean.isEmpty {
                    blocks.append(TimestampedSubtitleBlock(
                        index: blocks.count + 1,
                        startTime: blockStart,
                        endTime: max(blockEnd, blockStart + 0.3),
                        text: clean
                    ))
                }
                currentWords = [word]
                blockStart = wt.startTime
                blockEnd = wt.endTime
            } else {
                if currentWords.isEmpty { blockStart = wt.startTime }
                currentWords.append(word)
                blockEnd = wt.endTime
            }
        }

        if !currentWords.isEmpty {
            let rawBlock = currentWords.joined(separator: " ")
            let clean = intelligence.deterministicStage(raw: rawBlock, vocabulary: vocabulary)
            if !clean.isEmpty {
                blocks.append(TimestampedSubtitleBlock(
                    index: blocks.count + 1,
                    startTime: blockStart,
                    endTime: max(blockEnd, blockStart + 0.3),
                    text: clean
                ))
            }
        }
        return blocks
    }
}
