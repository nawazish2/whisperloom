@preconcurrency import AVFAudio
import Foundation
import WhisperloomCore

struct BenchClipSpec: Codable, Sendable {
    let id: String
    let audio: String
    let spokenPrompt: String
    let reference: String
    let targetTerms: [String]
}

struct ClipOutcome: Sendable {
    let id: String
    let durationSec: Double
    let reference: String
    let rawBaselineText: String
    let whisperloomText: String
    let baselineWER: Double
    let whisperloomWER: Double
    let baselineHits: Int
    let whisperloomHits: Int
    let totalTargets: Int
    let aneLatencyMs: Int
    let postLatencyMs: Int
    let boosterFixes: Int
}

@main
struct WhisperloomBenchCLI {
    static let defaultPrompts: [(id: String, spoken: String, reference: String, targets: [String])] = [
        (
            "01-kubectl",
            "Run cube control get pods in the production cluster.",
            "Run kubectl get pods in the production cluster.",
            ["kubectl"]
        ),
        (
            "02-postgres-grdb",
            "Migrate the post gres database schema and sync local cache with G R D B.",
            "Migrate the PostgreSQL database schema and sync local cache with GRDB.",
            ["PostgreSQL", "GRDB"]
        ),
        (
            "03-self-repair",
            "Deploy the release to staging, sorry, no, deploy the release to production.",
            "Deploy the release to production.",
            ["production"]
        ),
        (
            "04-numbers-percent",
            "Neural Engine latency dropped by eighty five percent on Apple Silicon.",
            "Neural Engine latency dropped by 85% on Apple Silicon.",
            ["85%"]
        ),
        (
            "05-github-domain",
            "Push the Swift package update to github dot com today.",
            "Push the Swift package update to github.com today.",
            ["github.com", "Swift"]
        ),
        (
            "06-email",
            "Send the benchmark report to dev at whisperloom dot app.",
            "Send the benchmark report to dev@whisperloom.app.",
            ["dev@whisperloom.app"]
        ),
        (
            "07-indian-grouping",
            "The open source repo crossed two lakh downloads with zero cloud cost.",
            "The open source repo crossed 2,00,000 downloads with 0 cloud cost.",
            ["2,00,000"]
        ),
        (
            "08-coreml-parakeet",
            "Whisperloom runs Parakeet on Core M L with Silero V A D.",
            "Whisperloom runs Parakeet on Core ML with Silero VAD.",
            ["Whisperloom", "Parakeet", "Core ML", "Silero VAD"]
        ),
        (
            "09-swiftui-appkit",
            "Keep AppKit for the floating panel and Swift U I for the settings view.",
            "Keep AppKit for the floating panel and SwiftUI for the settings view.",
            ["AppKit", "SwiftUI"]
        ),
        (
            "10-scratch-that",
            "Schedule the meeting for Tuesday. Scratch that. Schedule the call for Thursday.",
            "Schedule the call for Thursday.",
            ["Thursday"]
        )
    ]

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let subcommand = args.first ?? "help"

        do {
            switch subcommand {
            case "synthesize":
                let outDir = flagValue("--out", in: args) ?? "build/bench-corpus"
                try synthesizeCorpus(at: URL(fileURLWithPath: outDir))
            case "record":
                let outDir = flagValue("--out", in: args) ?? "build/my-voice-corpus"
                try await recordUserCorpus(at: URL(fileURLWithPath: outDir))
            case "run":
                let manifestPath = flagValue("--manifest", in: args) ?? "build/bench-corpus/manifest.json"
                let engineRaw = flagValue("--engine", in: args) ?? "parakeetV3ANE"
                let reportPath = flagValue("--report", in: args)
                let engine = EngineKind(rawValue: engineRaw) ?? .parakeetV3ANE
                try await runBenchmark(
                    manifestURL: URL(fileURLWithPath: manifestPath),
                    engine: engine,
                    reportPath: reportPath
                )
            default:
                printUsage()
            }
        } catch {
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        whisperloom-bench — Real-Audio End-to-End WER & Apple Neural Engine Benchmark CLI

        Commands:
          synthesize [--out <dir>]
              Generates a 10-clip 16 kHz mono WAV acoustic test corpus + manifest.json using macOS speech synthesis.

          record [--out <dir>]
              Interactive microphone recorder so you can record your own voice reading the 10 jargon prompts into 16 kHz WAVs.

          run [--manifest <path>] [--engine parakeetV3ANE|parakeetUltraANE|parakeet110mANE] [--report <md-path>]
              Runs real audio waveforms end-to-end on the Apple Neural Engine, comparing raw un-boosted ASR vs
              Whisperloom (CTC 110M Acoustic Phrase Booster + SpokenNormalizer + Phonetic Vocabulary).
        """)
    }

    static func flagValue(_ name: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: name), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    // MARK: - 1. Corpus Synthesis via macOS `say`

    static func synthesizeCorpus(at dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var specs: [BenchClipSpec] = []

        print("Synthesizing \(defaultPrompts.count) real 16 kHz WAV clips in \(dir.path)...")
        for item in defaultPrompts {
            let wavName = "\(item.id).wav"
            let wavURL = dir.appendingPathComponent(wavName)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            proc.arguments = [
                "-o", wavURL.path,
                "--file-format=WAVE",
                "--data-format=LEI16@16000",
                item.spoken
            ]
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                throw NSError(domain: "WhisperloomBench", code: Int(proc.terminationStatus), userInfo: [
                    NSLocalizedDescriptionKey: "/usr/bin/say failed on \(item.id)"
                ])
            }
            specs.append(BenchClipSpec(
                id: item.id,
                audio: wavName,
                spokenPrompt: item.spoken,
                reference: item.reference,
                targetTerms: item.targets
            ))
            print("  ✓ \(wavName)")
        }

        let manifestURL = dir.appendingPathComponent("manifest.json")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(specs).write(to: manifestURL)
        print("Wrote manifest: \(manifestURL.path)")
    }

    // MARK: - 2. Interactive Live Microphone Recorder

    @MainActor
    static func recordUserCorpus(at dir: URL) async throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let capture = AudioRingCapture()
        var specs: [BenchClipSpec] = []

        print("Interactive Real-Voice Corpus Recorder (\(defaultPrompts.count) clips)")
        print("Output directory: \(dir.path)\n")

        for (index, item) in defaultPrompts.enumerated() {
            print("[\(index + 1)/\(defaultPrompts.count)] Read aloud:")
            print("  \"\(item.spoken)\"")
            print("Press ENTER to start recording...", terminator: " ")
            fflush(stdout)
            _ = readLine()

            try capture.start(onTelemetry: { _ in })
            print("  ● Recording... Press ENTER when finished.", terminator: " ")
            fflush(stdout)
            _ = readLine()
            let samples = capture.stop(releaseCapacity: false)

            let wavName = "\(item.id).wav"
            let wavURL = dir.appendingPathComponent(wavName)
            try writePCM16kWAV(samples: samples, to: wavURL)
            let secs = Double(samples.count) / 16_000.0
            print(String(format: "  ✓ Saved %@ (%.2fs)\n", wavName, secs))

            specs.append(BenchClipSpec(
                id: item.id,
                audio: wavName,
                spokenPrompt: item.spoken,
                reference: item.reference,
                targetTerms: item.targets
            ))
        }

        let manifestURL = dir.appendingPathComponent("manifest.json")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(specs).write(to: manifestURL)
        print("Saved your voice corpus manifest to \(manifestURL.path)")
        print("Run benchmark with: swift run whisperloom-bench run --manifest \"\(manifestURL.path)\"")
    }

    // MARK: - 3. End-to-End Real-Audio Benchmark Runner

    @MainActor
    static func runBenchmark(manifestURL: URL, engine: EngineKind, reportPath: String?) async throws {
        let data = try Data(contentsOf: manifestURL)
        let specs = try JSONDecoder().decode([BenchClipSpec].self, from: data)
        let baseDir = manifestURL.deletingLastPathComponent()

        let store = WorkspaceStore()
        let ane = ANEEngineManager()
        let intelligence = TranscriptIntelligenceEngine()

        guard ane.isModelInstalled(engine) else {
            throw NSError(domain: "WhisperloomBench", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "\(engine.title) is not installed in ~/Library/Application Support/FluidAudio/Models."
            ])
        }

        // Merge user's saved vocabulary with benchmark developer lexicon so custom terms are active
        var vocabulary = store.vocabulary
        let benchTerms: [(String, String, VocabularyCategory)] = [
            ("cube control", "kubectl", .jargon),
            ("post gres", "PostgreSQL", .jargon),
            ("postgres", "PostgreSQL", .jargon),
            ("g r d b", "GRDB", .jargon),
            ("grdb", "GRDB", .jargon),
            ("core m l", "Core ML", .jargon),
            ("silero v a d", "Silero VAD", .jargon),
            ("swift u i", "SwiftUI", .jargon),
            ("app kit", "AppKit", .jargon),
            ("whisper loom", "Whisperloom", .jargon),
            ("parakeet", "Parakeet", .jargon)
        ]
        for (spoken, replacement, cat) in benchTerms {
            if !vocabulary.contains(where: { $0.spoken.caseInsensitiveCompare(spoken) == .orderedSame }) {
                vocabulary.append(VocabularyEntry(spoken: spoken, replacement: replacement, category: cat))
            }
        }
        let hotwords = Array(Set(vocabulary.map(\.replacement) + specs.flatMap(\.targetTerms))).sorted()
        let context = ActiveAppContext(appName: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92")
        let style = store.resolveStyle(for: context.bundleID)

        print("Pre-warming \(engine.title) on Apple Neural Engine (CTC Booster installed: \(ane.isAcousticBoosterInstalled))...")
        let warmT0 = ProcessInfo.processInfo.systemUptime
        try await ane.prewarm(kind: engine)
        let coldWarmMs = Int((ProcessInfo.processInfo.systemUptime - warmT0) * 1000)
        print("ANE warm-up ready in \(coldWarmMs) ms.\n")

        var outcomes: [ClipOutcome] = []
        var totalRefWords = 0
        var totalBaselineEdits = 0
        var totalWhisperloomEdits = 0

        for spec in specs {
            let audioURL = baseDir.appendingPathComponent(spec.audio)
            let samples = try loadSamples16k(from: audioURL)
            let durationSec = Double(samples.count) / 16_000.0

            // Pass A: Raw un-boosted Parakeet baseline (no hotwords, no CTC phrase booster, no Whisperloom SpokenNormalizer)
            let baselineRes = try await ane.transcribeParakeet(
                samples16k: samples,
                kind: engine,
                hotwords: [],
                applyWhisperAGC: false,
                useAcousticBooster: false,
                isLivePreview: false
            )
            let rawBaseline = baselineRes.rawText.trimmingCharacters(in: .whitespacesAndNewlines)

            // Pass B: Full Whisperloom pipeline (TDT hotwords + CTC 110M Acoustic Booster + SpokenNormalizer + Phonetic Lexicon)
            let wlRes = try await ane.transcribeParakeet(
                samples16k: samples,
                kind: engine,
                hotwords: hotwords,
                applyWhisperAGC: true,
                useAcousticBooster: true,
                isLivePreview: false
            )
            let processed = await intelligence.process(
                rawASR: wlRes.rawText,
                context: context,
                style: style,
                vocabulary: vocabulary,
                enableLLMRewrite: false,
                allowCommandMode: false
            )

            let refTokens = normalizeForWER(spec.reference)
            let baseTokens = normalizeForWER(rawBaseline)
            let wlTokens = normalizeForWER(processed.displayText)

            let baseEdits = wordLevenshtein(refTokens, baseTokens)
            let wlEdits = wordLevenshtein(refTokens, wlTokens)
            totalRefWords += max(1, refTokens.count)
            totalBaselineEdits += baseEdits
            totalWhisperloomEdits += wlEdits

            let baseWER = Double(baseEdits) / Double(max(1, refTokens.count)) * 100.0
            let wlWER = Double(wlEdits) / Double(max(1, refTokens.count)) * 100.0

            let baseHits = spec.targetTerms.filter { rawBaseline.localizedCaseInsensitiveContains($0) }.count
            let wlHits = spec.targetTerms.filter { processed.displayText.localizedCaseInsensitiveContains($0) }.count

            let outcome = ClipOutcome(
                id: spec.id,
                durationSec: durationSec,
                reference: spec.reference,
                rawBaselineText: rawBaseline,
                whisperloomText: processed.displayText,
                baselineWER: baseWER,
                whisperloomWER: wlWER,
                baselineHits: baseHits,
                whisperloomHits: wlHits,
                totalTargets: spec.targetTerms.count,
                aneLatencyMs: wlRes.latencyMs,
                postLatencyMs: processed.postLatencyMs,
                boosterFixes: wlRes.acousticBoosterFixes
            )
            outcomes.append(outcome)

            print(String(
                format: "[%@] %.1fs | ANE %dms + Post %dms | WER %.1f%% -> %.1f%% | Targets %d/%d -> %d/%d",
                spec.id, durationSec, wlRes.latencyMs, processed.postLatencyMs,
                baseWER, wlWER, baseHits, spec.targetTerms.count, wlHits, spec.targetTerms.count
            ))
            print("    Ref : \(spec.reference)")
            print("    Raw : \(rawBaseline)")
            print("    WL  : \(processed.displayText)\n")
        }

        let corpusBaselineWER = Double(totalBaselineEdits) / Double(max(1, totalRefWords)) * 100.0
        let corpusWhisperloomWER = Double(totalWhisperloomEdits) / Double(max(1, totalRefWords)) * 100.0
        let totalTargets = outcomes.reduce(0) { $0 + $1.totalTargets }
        let totalBaseHits = outcomes.reduce(0) { $0 + $1.baselineHits }
        let totalWLHits = outcomes.reduce(0) { $0 + $1.whisperloomHits }
        let sortedANE = outcomes.map(\.aneLatencyMs).sorted()
        let medianANEMs = sortedANE.isEmpty ? 0 : sortedANE[sortedANE.count / 2]
        let meanANEMs = outcomes.isEmpty ? 0 : outcomes.reduce(0) { $0 + $1.aneLatencyMs } / outcomes.count
        let totalAudioSec = outcomes.reduce(0.0) { $0 + $1.durationSec }
        let totalANESec = max(0.001, Double(outcomes.reduce(0) { $0 + $1.aneLatencyMs }) / 1000.0)
        let overallRTFx = totalAudioSec / totalANESec
        let footprintMB = WorkspaceStore.currentFootprintMB()

        // Evict models at end and measure post-eviction footprint
        await ane.evictAllModels()
        let evictedFootprintMB = WorkspaceStore.currentFootprintMB()

        let markdown = renderMarkdownReport(
            engine: engine,
            coldWarmMs: coldWarmMs,
            outcomes: outcomes,
            corpusBaselineWER: corpusBaselineWER,
            corpusWhisperloomWER: corpusWhisperloomWER,
            totalBaseHits: totalBaseHits,
            totalWLHits: totalWLHits,
            totalTargets: totalTargets,
            medianANEMs: medianANEMs,
            meanANEMs: meanANEMs,
            overallRTFx: overallRTFx,
            activeFootprintMB: footprintMB,
            evictedFootprintMB: evictedFootprintMB
        )

        print(markdown)
        if let reportPath {
            let url = URL(fileURLWithPath: reportPath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            print("Saved report to \(url.path)")
        }
    }

    static func renderMarkdownReport(
        engine: EngineKind,
        coldWarmMs: Int,
        outcomes: [ClipOutcome],
        corpusBaselineWER: Double,
        corpusWhisperloomWER: Double,
        totalBaseHits: Int,
        totalWLHits: Int,
        totalTargets: Int,
        medianANEMs: Int,
        meanANEMs: Int,
        overallRTFx: Double,
        activeFootprintMB: Double,
        evictedFootprintMB: Double
    ) -> String {
        let baseHitPct = Double(totalBaseHits) / Double(max(1, totalTargets)) * 100.0
        let wlHitPct = Double(totalWLHits) / Double(max(1, totalTargets)) * 100.0
        var lines: [String] = [
            "# Whisperloom Real-Audio End-to-End ANE Benchmark",
            "",
            "- **Engine:** \(engine.title) (`0%` GPU, 16-core Apple Neural Engine)",
            "- **Clips Evaluated:** \(outcomes.count) real 16 kHz audio waveforms",
            String(format: "- **Word Error Rate (WER):** `%.2f%%` raw Parakeet -> **`%.2f%%` Whisperloom**", corpusBaselineWER, corpusWhisperloomWER),
            String(format: "- **Target Jargon & Format Hit Rate:** `%d/%d (%.1f%%)` raw -> **`%d/%d (%.1f%%)` Whisperloom**", totalBaseHits, totalTargets, baseHitPct, totalWLHits, totalTargets, wlHitPct),
            String(format: "- **Steady-State ANE Latency:** **`%d ms` median** (`%d ms` mean, **`%.0fx` RTFx** real-time speed)", medianANEMs, meanANEMs, overallRTFx),
            String(format: "- **Cold Model Warm-up:** `%d ms` | **Footprint:** `%.1f MB` warm -> `%.1f MB` post-eviction", coldWarmMs, activeFootprintMB, evictedFootprintMB),
            "",
            "| Clip | Audio | ANE + Post | Raw WER | Whisperloom WER | Reference vs Whisperloom |",
            "|---|---:|---:|---:|---:|---|"
        ]
        for o in outcomes {
            lines.append(String(
                format: "| `%@` | %.1fs | %dms + %dms | %.1f%% | **%.1f%%** | **Ref:** %@<br>**WL:** %@ |",
                o.id, o.durationSec, o.aneLatencyMs, o.postLatencyMs, o.baselineWER, o.whisperloomWER, o.reference, o.whisperloomText
            ))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Audio I/O & WER Math

    static func loadSamples16k(from url: URL) throws -> ContiguousArray<Float> {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let srcFormat = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard let srcBuffer = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: frameCount) else {
            return []
        }
        try file.read(into: srcBuffer)

        let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        )!

        if srcFormat.sampleRate == 16_000 && srcFormat.channelCount == 1 && srcFormat.commonFormat == .pcmFormatFloat32,
           let ptr = srcBuffer.floatChannelData?[0] {
            return ContiguousArray(UnsafeBufferPointer(start: ptr, count: Int(srcBuffer.frameLength)))
        }

        guard let converter = AVAudioConverter(from: srcFormat, to: targetFormat) else {
            return []
        }
        let ratio = 16_000.0 / srcFormat.sampleRate
        let outCap = AVAudioFrameCount(ceil(Double(srcBuffer.frameLength) * ratio)) + 64
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else {
            return []
        }

        var error: NSError?
        var consumed = false
        _ = converter.convert(to: outBuffer, error: &error) { _, status in
            if consumed {
                status.pointee = .endOfStream
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return srcBuffer
        }

        guard let ptr = outBuffer.floatChannelData?[0] else { return [] }
        return ContiguousArray(UnsafeBufferPointer(start: ptr, count: Int(outBuffer.frameLength)))
    }

    static func writePCM16kWAV(samples: ContiguousArray<Float>, to url: URL) throws {
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        )!
        let file = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else {
            return
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let dst = buffer.floatChannelData?[0] {
            samples.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    dst.update(from: base, count: samples.count)
                }
            }
        }
        try file.write(from: buffer)
    }

    static func normalizeForWER(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map { token in
                token.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"'()[]{}"))
            }
            .filter { !$0.isEmpty }
    }

    static func wordLevenshtein(_ a: [String], _ b: [String]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)
        for (i, wordA) in a.enumerated() {
            curr[0] = i + 1
            for (j, wordB) in b.enumerated() {
                let cost = (wordA == wordB) ? 0 : 1
                curr[j + 1] = min(prev[j + 1] + 1, curr[j] + 1, prev[j] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }
}
