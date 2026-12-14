import Foundation

public struct WERResult: Sendable, Equatable {
    public let substitutions: Int
    public let insertions: Int
    public let deletions: Int
    public let referenceWordCount: Int

    public var totalErrors: Int { substitutions + insertions + deletions }

    public var wer: Double {
        guard referenceWordCount > 0 else { return 0 }
        return Double(totalErrors) / Double(referenceWordCount)
    }

    public var accuracyPercent: Double {
        max(0, (1.0 - wer) * 100.0)
    }
}

public struct BenchmarkSentence: Sendable {
    public let reference: String
    public let simulatedRawASR: String
    public let keyJargon: [String]

    public init(reference: String, simulatedRawASR: String, keyJargon: [String]) {
        self.reference = reference
        self.simulatedRawASR = simulatedRawASR
        self.keyJargon = keyJargon
    }
}

public struct BenchmarkReport: Sendable {
    public let sentenceCount: Int
    public let rawWER: Double
    public let postCleanupWER: Double
    public let jargonHitRateBefore: Double
    public let jargonHitRateAfter: Double
    public let averageCleanupMs: Double

    public var relativeWERReductionPercent: Double {
        guard rawWER > 0 else { return 0 }
        return ((rawWER - postCleanupWER) / rawWER) * 100.0
    }
}

/// Quantitative WER & technical-jargon benchmark harness (Spec Section 10).
/// Measures exact word-level Levenshtein WER, jargon hit rate, and post-processing latency across a 50-sentence corpus.
public enum WERBenchmarkHarness {
    public static func computeWER(reference: String, hypothesis: String) -> WERResult {
        let ref = normalizeWords(reference)
        let hyp = normalizeWords(hypothesis)

        let m = ref.count
        let n = hyp.count
        if m == 0 {
            return WERResult(substitutions: 0, insertions: n, deletions: 0, referenceWordCount: 0)
        }
        if n == 0 {
            return WERResult(substitutions: 0, insertions: 0, deletions: m, referenceWordCount: m)
        }

        // DP table tracking (cost, subs, ins, dels)
        var dp = Array(
            repeating: Array(repeating: (cost: 0, s: 0, ins: 0, d: 0), count: n + 1),
            count: m + 1
        )
        for i in 1...m { dp[i][0] = (i, 0, 0, i) }
        for j in 1...n { dp[0][j] = (j, 0, j, 0) }

        for i in 1...m {
            for j in 1...n {
                if ref[i - 1] == hyp[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1]
                } else {
                    let sub = dp[i - 1][j - 1]
                    let del = dp[i - 1][j]
                    let ins = dp[i][j - 1]

                    let subCost = sub.cost + 1
                    let delCost = del.cost + 1
                    let insCost = ins.cost + 1

                    if subCost <= delCost && subCost <= insCost {
                        dp[i][j] = (subCost, sub.s + 1, sub.ins, sub.d)
                    } else if delCost <= insCost {
                        dp[i][j] = (delCost, del.s, del.ins, del.d + 1)
                    } else {
                        dp[i][j] = (insCost, ins.s, ins.ins + 1, ins.d)
                    }
                }
            }
        }

        let final = dp[m][n]
        return WERResult(substitutions: final.s, insertions: final.ins, deletions: final.d, referenceWordCount: m)
    }

    public static func runCorpusBenchmark(
        corpus: [BenchmarkSentence] = developerJargonCorpus,
        vocabulary: [VocabularyEntry],
        engine: TranscriptIntelligenceEngine = TranscriptIntelligenceEngine()
    ) -> BenchmarkReport {
        var totalRawErrors = 0
        var totalPostErrors = 0
        var totalRefWords = 0

        var totalJargon = 0
        var hitsBefore = 0
        var hitsAfter = 0

        let t0 = ProcessInfo.processInfo.systemUptime

        for item in corpus {
            let rawMetric = computeWER(reference: item.reference, hypothesis: item.simulatedRawASR)
            let cleaned = engine.deterministicStage(raw: item.simulatedRawASR, vocabulary: vocabulary)
            let postMetric = computeWER(reference: item.reference, hypothesis: cleaned)

            totalRawErrors += rawMetric.totalErrors
            totalPostErrors += postMetric.totalErrors
            totalRefWords += rawMetric.referenceWordCount

            for term in item.keyJargon {
                totalJargon += 1
                if item.simulatedRawASR.contains(term) { hitsBefore += 1 }
                if cleaned.contains(term) { hitsAfter += 1 }
            }
        }

        let elapsedMs = (ProcessInfo.processInfo.systemUptime - t0) * 1000.0

        return BenchmarkReport(
            sentenceCount: corpus.count,
            rawWER: totalRefWords > 0 ? Double(totalRawErrors) / Double(totalRefWords) : 0,
            postCleanupWER: totalRefWords > 0 ? Double(totalPostErrors) / Double(totalRefWords) : 0,
            jargonHitRateBefore: totalJargon > 0 ? Double(hitsBefore) / Double(totalJargon) : 1,
            jargonHitRateAfter: totalJargon > 0 ? Double(hitsAfter) / Double(totalJargon) : 1,
            averageCleanupMs: corpus.isEmpty ? 0 : elapsedMs / Double(corpus.count)
        )
    }

    private static func normalizeWords(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet.punctuationCharacters) }
            .filter { !$0.isEmpty }
    }

    /// 50-sentence developer & technical jargon benchmark suite covering real dictation misrecognitions.
    public static let developerJargonCorpus: [BenchmarkSentence] = [
        BenchmarkSentence(reference: "Connect Mongoose to the MERN backend.", simulatedRawASR: "um connect mango's to the mern backend.", keyJargon: ["Mongoose", "MERN"]),
        BenchmarkSentence(reference: "Run kubectl apply on the Kubernetes cluster.", simulatedRawASR: "run cube control apply on the kuber netties cluster.", keyJargon: ["kubectl", "Kubernetes"]),
        BenchmarkSentence(reference: "Migrate MySQL tables into SQLite with GRDB.", simulatedRawASR: "uh migrate my sequel tables into sequel lite with grdb.", keyJargon: ["MySQL", "SQLite", "GRDB"]),
        BenchmarkSentence(reference: "Eliminate RAM bloating on Apple Silicon.", simulatedRawASR: "<unk>eliminate ramp bloating on apple silicon.<unk>", keyJargon: ["RAM", "Apple Silicon"]),
        BenchmarkSentence(reference: "Compile Core ML weights for the Neural Engine.", simulatedRawASR: "compile core ml weights for the neural engine.", keyJargon: ["Core ML", "Neural Engine"]),
        BenchmarkSentence(reference: "Open Xcode and inspect SwiftUI layout bounds.", simulatedRawASR: "open xcode and inspect swift ui layout bounds.", keyJargon: ["Xcode", "SwiftUI"]),
        BenchmarkSentence(reference: "Push the branch to GitHub after tests pass.", simulatedRawASR: "push the branch to github after tests pass.", keyJargon: ["GitHub"]),
        BenchmarkSentence(reference: "Run MLX quantization benchmarks on macOS.", simulatedRawASR: "run mlx quantization benchmarks on macos.", keyJargon: ["MLX", "macOS"]),
        BenchmarkSentence(reference: "Use Silero VAD to strip silence frames.", simulatedRawASR: "use silero vad to strip silence frames [BLANK_AUDIO]", keyJargon: ["Silero VAD"]),
        BenchmarkSentence(reference: "Deploy GraphQL subscriptions over WebSockets.", simulatedRawASR: "um deploy graph ql subscriptions over web sockets.", keyJargon: ["GraphQL", "WebSockets"]),
        BenchmarkSentence(reference: "Configure PostgreSQL connection pooling in TypeScript.", simulatedRawASR: "configure post gres connection pooling in type script.", keyJargon: ["PostgreSQL", "TypeScript"]),
        BenchmarkSentence(reference: "Register an AXObserver on the focused text field.", simulatedRawASR: "register an ax observer on the focused text field.", keyJargon: ["AXObserver"]),
        BenchmarkSentence(reference: "Never read passwords from AXSecureTextField.", simulatedRawASR: "never read passwords from ax secure text field.", keyJargon: ["AXSecureTextField"]),
        BenchmarkSentence(reference: "Measure WER across fifty jargon sentences.", simulatedRawASR: "uh measure wer across fifty jargon sentences.", keyJargon: ["WER"]),
        BenchmarkSentence(reference: "Verify OAuth token refresh in Next.js middleware.", simulatedRawASR: "verify o auth token refresh in next js middleware.", keyJargon: ["OAuth", "Next.js"]),
        BenchmarkSentence(reference: "Compare Parakeet TDT against WhisperKit latency.", simulatedRawASR: "compare parakeet tdt against whisper kit latency.", keyJargon: ["Parakeet", "WhisperKit"]),
        BenchmarkSentence(reference: "Keep idle RAM under fifty megabytes on macOS.", simulatedRawASR: "keep idle ram under fifty megabytes on macos.", keyJargon: ["RAM", "macOS"]),
        BenchmarkSentence(reference: "Render the waveform with Core Animation layers.", simulatedRawASR: "render the waveform with core animation layers.", keyJargon: ["Core Animation"]),
        BenchmarkSentence(reference: "Check https://github.com/nawazish2/whisperloom for issues.", simulatedRawASR: "check https://github.com/nawazish2/whisperloom for issues.", keyJargon: ["https://github.com/nawazish2/whisperloom"]),
        BenchmarkSentence(reference: "Avoid vibe-coded templates and heavy shadows.", simulatedRawASR: "avoid vibecoated templates and heavy shadows.", keyJargon: ["vibe-coded"]),
        BenchmarkSentence(reference: "Benchmark Granola and Wispr Flow memory impact.", simulatedRawASR: "benchmark granula and whisper flow memory impact.", keyJargon: ["Granola", "Wispr Flow"]),
        BenchmarkSentence(reference: "Use BetterWispr as clean UI inspiration.", simulatedRawASR: "use better whisper as clean ui inspiration.", keyJargon: ["BetterWispr"]),
        BenchmarkSentence(reference: "Adopt macOS Liquid Glass without glass on glass.", simulatedRawASR: "adopt macos liquid glass without glass on glass.", keyJargon: ["macOS", "Liquid Glass"]),
        BenchmarkSentence(reference: "Pre-allocate the non-activating NSPanel at launch.", simulatedRawASR: "pre-allocate the non-activating ns panel at launch.", keyJargon: ["NSPanel"]),
        BenchmarkSentence(reference: "Use CGEventTap for reliable global shortcuts.", simulatedRawASR: "use cg event tap for reliable global shortcuts.", keyJargon: ["CGEventTap"]),
        BenchmarkSentence(reference: "Enable SMAppService for launch at login.", simulatedRawASR: "enable sm app service for launch at login.", keyJargon: ["SMAppService"]),
        BenchmarkSentence(reference: "Capture 16 kHz mono audio via AVAudioEngine.", simulatedRawASR: "capture 16 khz mono audio via av audio engine.", keyJargon: ["AVAudioEngine"]),
        BenchmarkSentence(reference: "Use FoundationModels for local self-corrections.", simulatedRawASR: "use foundation models for local self-corrections.", keyJargon: ["FoundationModels"]),
        BenchmarkSentence(reference: "Benchmark SpeechAnalyzer against Parakeet on ANE.", simulatedRawASR: "benchmark speech analyzer against parakeet on ane.", keyJargon: ["SpeechAnalyzer", "Parakeet", "ANE"]),
        BenchmarkSentence(reference: "Seed names locally with the Contacts framework.", simulatedRawASR: "seed names locally with the contacts framework.", keyJargon: ["Contacts"]),
        BenchmarkSentence(reference: "Compute Double Metaphone codes for phonetic matching.", simulatedRawASR: "compute double metaphone codes for phonetic matching.", keyJargon: ["Double Metaphone"]),
        BenchmarkSentence(reference: "Filter out semantic rewrites before promoting terms.", simulatedRawASR: "um, uh, filter out semantic rewrites before promoting terms.", keyJargon: ["rewrites"]),
        BenchmarkSentence(reference: "Track corrections per 100 dictated words weekly.", simulatedRawASR: "track corrections per 100 dictated words weekly.", keyJargon: ["100"]),
        BenchmarkSentence(reference: "Restore NSPasteboard contents cleanly after Cmd+V.", simulatedRawASR: "restore ns pasteboard contents cleanly after cmd+v.", keyJargon: ["NSPasteboard"]),
        BenchmarkSentence(reference: "Never steal focus when showing the floating pill.", simulatedRawASR: "never steal focus when showing the floating pill.", keyJargon: ["focus"]),
        BenchmarkSentence(reference: "Support Reduce Motion and Reduce Transparency modes.", simulatedRawASR: "support reduce motion and reduce transparency modes.", keyJargon: ["Reduce Motion", "Reduce Transparency"]),
        BenchmarkSentence(reference: "Test across VS Code, Slack, Safari, and Ghostty.", simulatedRawASR: "test across vs code, slack, safari, and ghostty.", keyJargon: ["VS Code", "Ghostty"]),
        BenchmarkSentence(reference: "Export meeting transcripts as Markdown or SRT.", simulatedRawASR: "export meeting transcripts as markdown or srt.", keyJargon: ["Markdown", "SRT"]),
        BenchmarkSentence(reference: "Use ScreenCaptureKit for bot-free system audio.", simulatedRawASR: "use screen capture kit for bot-free system audio.", keyJargon: ["ScreenCaptureKit"]),
        BenchmarkSentence(reference: "Evict Core ML weights after idle timeout expires.", simulatedRawASR: "evict core ml weights after idle timeout expires.", keyJargon: ["Core ML"]),
        BenchmarkSentence(reference: "Boost custom vocabulary in the TDT decoder logits.", simulatedRawASR: "boost custom vocabulary in the tdt decoder logits.", keyJargon: ["TDT"]),
        BenchmarkSentence(reference: "Apply vDSP auto-gain for whispered speech at night.", simulatedRawASR: "apply vdsp auto-gain for whispered speech at night.", keyJargon: ["vDSP"]),
        BenchmarkSentence(reference: "Verify zero heap allocations on CoreAudio threads.", simulatedRawASR: "verify zero heap allocations on core audio threads.", keyJargon: ["CoreAudio"]),
        BenchmarkSentence(reference: "Notarize the signed release bundle with Developer ID.", simulatedRawASR: "notarize the signed release bundle with developer id.", keyJargon: ["Developer ID"]),
        BenchmarkSentence(reference: "Keep SQLite WAL mode enabled in GRDB.", simulatedRawASR: "keep sequel lite wal mode enabled in grdb.", keyJargon: ["SQLite", "GRDB"]),
        BenchmarkSentence(reference: "Press Escape anytime to cancel dictation cleanly.", simulatedRawASR: "uh press escape anytime to cancel dictation cleanly.", keyJargon: ["Escape"]),
        BenchmarkSentence(reference: "Press Cmd+Z to undo the full dictated block.", simulatedRawASR: "press cmd+z to undo the full dictated block.", keyJargon: ["Cmd+Z"]),
        BenchmarkSentence(reference: "Ship Tuesday. Actually no, ship Thursday.", simulatedRawASR: "let us ship Tuesday. scratch that Ship Tuesday. Actually no, ship Thursday.", keyJargon: ["Thursday"]),
        BenchmarkSentence(reference: "Check Redis cache hit ratios in production.", simulatedRawASR: "um check redis cache hit ratios in production.", keyJargon: ["Redis"]),
        BenchmarkSentence(reference: "Review Docker containers and Terraform state.", simulatedRawASR: "review docker containers and terraform state.", keyJargon: ["Docker", "Terraform"])
    ]
}
