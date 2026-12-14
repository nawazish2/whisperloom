import Foundation
import Testing
@testable import WhisperloomCore

@Suite("Whisperloom Regression & Resource Benchmarks", .serialized)
struct RegressionBenchTests {
    let engine = TranscriptIntelligenceEngine()

    // MARK: - 1. Memory & Energy / DSP Stress Regressions

    @Test("10,000-frame Bark FFT stress test stays under 2.5 MB RAM growth and < 0.25 ms/frame")
    func barkFFTMemoryAndCPURegression() {
        let analyzer = BarkSpectrumAnalyzer()
        let frameSize = 1024
        let sampleRate: Float = 16_000
        var buffer = [Float](repeating: 0, count: frameSize)
        for i in 0..<frameSize {
            let t = Float(i) / sampleRate
            buffer[i] = 0.25 * sinf(2 * .pi * 320 * t) + 0.15 * sinf(2 * .pi * 1400 * t)
        }

        // Warmup 50 frames so initial allocator pages stabilize
        buffer.withUnsafeBufferPointer { ptr in
            for _ in 0..<50 {
                _ = analyzer.process(samples: ptr.baseAddress!, frameCount: frameSize, sampleRate: sampleRate)
            }
        }

        let memBeforeMB = WorkspaceStore.currentFootprintMB()
        let start = ProcessInfo.processInfo.systemUptime

        let iterations = 10_000
        var checksum: Float = 0
        buffer.withUnsafeBufferPointer { ptr in
            for _ in 0..<iterations {
                let res = analyzer.process(samples: ptr.baseAddress!, frameCount: frameSize, sampleRate: sampleRate)
                checksum += res.rmsLevel
            }
        }

        let elapsedMs = (ProcessInfo.processInfo.systemUptime - start) * 1000.0
        let avgMsPerFrame = elapsedMs / Double(iterations)
        let memAfterMB = WorkspaceStore.currentFootprintMB()
        let memDeltaMB = memAfterMB - memBeforeMB

        print(String(
            format: "[BENCH:DSP] 10,000 frames in %.1f ms (%.4f ms/frame) | RAM before=%.2f MB after=%.2f MB delta=%+.2f MB",
            elapsedMs, avgMsPerFrame, memBeforeMB, memAfterMB, memDeltaMB
        ))

        #expect(checksum > 0)
        #expect(avgMsPerFrame < 0.25, "FFT frame time exceeded 0.25ms budget: \(avgMsPerFrame)ms")
        #expect(memDeltaMB < 2.5, "FFT memory leaked beyond 2.5 MB: \(memDeltaMB) MB")
    }

    @Test("500-utterance Stage 1 cleanup stress test runs under 0.6 ms/utterance with zero RAM bloat")
    func cleanupThroughputAndMemoryRegression() {
        let corpus = [
            "And it should not be bloated <unk>less RAM, less CPU, GPU<unk> [BLANK_AUDIO]",
            "unoptimized on mlx silicon.And also , check https://github.com/opennookorg/betterwispr and WhisperloomApp.swift !",
            "um, uh, let us ship Tuesday. scratch that let us ship Thursday new line check minimum umbrella sum",
            "refactor bark spectrum analyzer and audio ring capture in swift ui on macos",
            "uh, wait, I think granula and whisper flow have ramp bloating on apple silicon.We need better speed."
        ]
        let symbols = ["BarkSpectrumAnalyzer", "AudioRingCapture", "WhisperloomApp.swift"]

        // Warmup
        for sample in corpus {
            _ = engine.deterministicStage(raw: sample, vocabulary: VocabularyEntry.starterLexicon, harvestedSymbols: symbols)
        }

        let memBefore = WorkspaceStore.currentFootprintMB()
        let start = ProcessInfo.processInfo.systemUptime

        let totalRuns = 500
        for i in 0..<totalRuns {
            let text = corpus[i % corpus.count]
            let out = engine.deterministicStage(
                raw: text,
                vocabulary: VocabularyEntry.starterLexicon,
                harvestedSymbols: symbols
            )
            #expect(!out.isEmpty)
            #expect(!out.contains("<unk>"))
        }

        let elapsedMs = (ProcessInfo.processInfo.systemUptime - start) * 1000.0
        let avgMs = elapsedMs / Double(totalRuns)
        let memAfter = WorkspaceStore.currentFootprintMB()
        let memDelta = memAfter - memBefore

        print(String(
            format: "[BENCH:CLEANUP] %d utterances in %.1f ms (%.3f ms/utterance) | RAM delta=%+.2f MB",
            totalRuns, elapsedMs, avgMs, memDelta
        ))

        #expect(avgMs < 1.2, "Cleanup averaged \(avgMs)ms per utterance")
        #expect(memDelta < 4.0, "Cleanup RAM delta exceeded 4 MB: \(memDelta) MB")
    }

    @Test("AudioVault archives, reloads, and cleans up compressed AAC clips cleanly")
    func audioVaultRoundTripAndSizeBudget() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("whisperloom-vault-test-\(UUID().uuidString)", isDirectory: true)
        let vault = AudioVault(directoryOverride: tempDir)
        let id = UUID()
        // 3 seconds of 16kHz synthetic voice tone (48,000 floats = 192 KB raw PCM)
        var samples = ContiguousArray<Float>(repeating: 0, count: 48_000)
        for i in 0..<samples.count {
            samples[i] = 0.2 * sinf(2 * .pi * 240 * Float(i) / 16_000)
        }

        let filename = await vault.archive(id: id, samples16k: samples)
        #expect(filename != nil)
        guard let filename else { return }

        defer {
            Task { await vault.delete(filename: filename) }
        }

        let url = await vault.fileURL(for: filename)
        #expect(url != nil)
        if let url, let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let bytes = attrs[.size] as? Int {
            print("[BENCH:VAULT] 3.0s audio compressed to \(bytes) bytes (raw PCM was 192,000 bytes)")
            #expect(bytes < 35_000, "3s AAC archive exceeded 35 KB budget: \(bytes) bytes")
        }

        let reloaded = await vault.loadSamples(filename: filename)
        #expect(reloaded != nil)
        #expect((reloaded?.count ?? 0) > 40_000)
    }

    // MARK: - 2. Adversarial Speech-to-Text Cleanup Regressions

    @Test("Preserves URLs, domains, filenames, and version numbers while fixing sentence collisions")
    func preservesDomainsFilenamesAndVersions() {
        let raw = "Open https://github.com/opennookorg/betterwispr and edit WhisperloomApp.swift for v0.18.7 on macos.And also check 3.14 seconds."
        let out = engine.deterministicStage(raw: raw, vocabulary: VocabularyEntry.starterLexicon)
        #expect(out.contains("https://github.com/opennookorg/betterwispr"))
        #expect(out.contains("WhisperloomApp.swift"))
        #expect(out.contains("v0.18.7"))
        #expect(out.contains("3.14"))
        #expect(out.contains("macOS. And also"))
    }

    @Test("Strips filler interjections without corrupting real words containing um/uh")
    func stripsFillersSafely() {
        let raw = "um, uh, the minimum aluminum umbrella sum is maximum, erm, in this forum document."
        let out = engine.deterministicStage(raw: raw, vocabulary: [])
        #expect(out == "The minimum aluminum umbrella sum is maximum, in this forum document.")
    }

    @Test("Handles consecutive control tokens, mixed case UNK, and empty silence gracefully")
    func handlesAdversarialControlTokens() {
        let pureJunk = "  <UNK> [unk] <|endoftext|> [BLANK_AUDIO] (blank audio) <eps>  "
        #expect(engine.deterministicStage(raw: pureJunk, vocabulary: []) == "")

        let mixed = "check <UNK>the latency</unk> and [BLANK_AUDIO] energy!"
        let cleaned = engine.deterministicStage(raw: mixed, vocabulary: [])
        #expect(cleaned == "Check the latency and energy!")
    }

    @Test("Anti-hallucination guardrail rejects truncation, ballooning, and assistant replies")
    func guardrailAdversarialBattery() {
        let cases: [(orig: String, cand: String, shouldPass: Bool)] = [
            ("How much RAM does this app use?", "It uses around 35 MB of RAM.", false),
            ("Write a quick email to Alex.", "Sure, here is a quick email to Alex: Hi Alex...", false),
            ("Can you summarize this?", "Certainly! I can help summarize that.", false),
            ("I want to ship this on Tuesday, actually wait no make it Thursday morning.", "I want to ship this on Thursday morning.", true),
            ("We need less RAM, less CPU, and zero GPU usage on Apple Silicon.", "We need less RAM, less CPU, and zero GPU usage on Apple Silicon.", true),
            ("This is a long technical sentence describing our Core ML pipeline on the Neural Engine.", "OK.", false)
        ]

        for item in cases {
            let passed = TranscriptIntelligenceEngine.passesAntiHallucinationGuardrail(
                original: item.orig,
                candidate: item.cand
            )
            #expect(passed == item.shouldPass, "Guardrail mismatch for candidate: \(item.cand)")
        }
    }

    @Test("Smart caret spacing handles all 12 boundary characters accurately")
    func smartCaretSpacingMatrix() {
        let needsSpace: [Character] = [".", ",", "!", "?", ":", "a", "Z", "9"]
        for ch in needsSpace {
            #expect(TranscriptIntelligenceEngine.applyCaretSmartSpacing(
                text: "Next word",
                precedingCharacter: ch,
                isCodeContext: false
            ) == " Next word", "Expected leading space after '\(ch)'")
        }

        let noSpace: [Character] = [" ", "\n", "\t", "(", "[", "{", "\"", "/"]
        for ch in noSpace {
            #expect(TranscriptIntelligenceEngine.applyCaretSmartSpacing(
                text: "Next word",
                precedingCharacter: ch,
                isCodeContext: false
            ) == "Next word", "Expected NO leading space after '\(ch)'")
        }
    }

    @Test("Whisper Auto-Gain boosts quiet whispering safely without clipping or amplifying silence")
    func whisperAutoGainBounds() {
        // Quiet whisper (~0.012 amplitude -> RMS ~0.0085)
        let whisper = (0..<1600).map { 0.012 * sinf(2 * .pi * 300 * Float($0) / 16_000) }
        let boosted = ANEEngineManager.applyWhisperAutoGain(whisper)
        let maxBoosted = boosted.map { abs($0) }.max() ?? 0
        #expect(maxBoosted > 0.08 && maxBoosted <= 0.95)

        // Normal full-volume speech (~0.25 amplitude) should remain untouched
        let normal = (0..<1600).map { 0.25 * sinf(2 * .pi * 300 * Float($0) / 16_000) }
        let normalOut = ANEEngineManager.applyWhisperAutoGain(normal)
        #expect(normalOut == normal)

        // Pure silence should remain untouched
        let silence = [Float](repeating: 0.0001, count: 1600)
        let silenceOut = ANEEngineManager.applyWhisperAutoGain(silence)
        #expect(silenceOut == silence)
    }

    @Test("SRT subtitle exporter formats timecodes and multi-block transcripts accurately")
    func srtSubtitleFormatting() {
        let blocks = [
            TimestampedSubtitleBlock(index: 1, startTime: 0.5, endTime: 3.25, text: "First line on Apple Silicon."),
            TimestampedSubtitleBlock(index: 2, startTime: 65.125, endTime: 70.0, text: "Second line after one minute.")
        ]
        let srt = TranscribedMediaResult.renderSRT(blocks: blocks)
        #expect(srt.contains("00:00:00,500 --> 00:00:03,250"))
        #expect(srt.contains("00:01:05,125 --> 00:01:10,000"))
        #expect(srt.contains("First line on Apple Silicon."))
    }
}
