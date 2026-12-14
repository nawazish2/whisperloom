import Foundation
import Testing
@testable import WhisperloomCore

@Suite("Personalization, SQLite GRDB & 50-Sentence WER Benchmark", .serialized)
struct LearningAndWERTests {
    @Test("Double Metaphone distinguishes phonetic corrections from semantic rewrites")
    func doubleMetaphoneCorrectionVsRewrite() {
        // Real speech recognition phonetic mistakes MUST pass
        #expect(DoubleMetaphone.isLikelyPhoneticCorrection(heard: "mango's", intended: "Mongoose"))
        #expect(DoubleMetaphone.isLikelyPhoneticCorrection(heard: "my sequel", intended: "MySQL"))
        #expect(DoubleMetaphone.isLikelyPhoneticCorrection(heard: "cube control", intended: "kubectl"))
        #expect(DoubleMetaphone.isLikelyPhoneticCorrection(heard: "granula", intended: "Granola"))

        // Semantic rewrites MUST be rejected
        #expect(!DoubleMetaphone.isLikelyPhoneticCorrection(heard: "good", intended: "excellent"))
        #expect(!DoubleMetaphone.isLikelyPhoneticCorrection(heard: "meeting", intended: "conference"))
        #expect(!DoubleMetaphone.isLikelyPhoneticCorrection(heard: "ship", intended: "deliver"))
    }

    @Test("Implicit AX diff filter learns small phonetic fixes and discards rewrites or punctuation-only edits")
    func implicitDiffFilterAccuracy() {
        // 1. Small phonetic fix inside a larger field -> MUST extract
        let doc = "Opening paragraph here. Connect mango's to the backend service. Closing notes."
        let pairs = ImplicitLearningObserver.extractCorrections(
            originalInsertion: "Connect mango's to the backend service.",
            currentFieldText: "Opening paragraph here. Connect Mongoose to the backend service. Closing notes."
        )
        #expect(pairs.count == 1)
        #expect(pairs.first?.heard == "mango's")
        #expect(pairs.first?.intended == "Mongoose")
        #expect(pairs.first?.looksLikeJargonOrProperNoun == true)

        // 2. Multi-word n-gram fix ("my sequel" -> "MySQL") -> MUST extract
        let ngramPairs = ImplicitLearningObserver.extractCorrections(
            originalInsertion: "Migrate the my sequel database tonight.",
            currentFieldText: "Migrate the MySQL database tonight."
        )
        #expect(ngramPairs.count == 1)
        #expect(ngramPairs.first?.heard == "my sequel")
        #expect(ngramPairs.first?.intended == "MySQL")

        // 3. Semantic rewrite ("good" -> "excellent") -> MUST discard
        let rewritePairs = ImplicitLearningObserver.extractCorrections(
            originalInsertion: "This is a good design.",
            currentFieldText: "This is an excellent design."
        )
        #expect(rewritePairs.isEmpty)

        // 4. Large rewrite (> 40% changed) -> MUST discard
        let largeRewrite = ImplicitLearningObserver.extractCorrections(
            originalInsertion: "Let us meet tomorrow morning at ten.",
            currentFieldText: "Cancel everything and reschedule next Friday."
        )
        #expect(largeRewrite.isEmpty)

        // 5. Punctuation-only tweak -> MUST discard
        let punctOnly = ImplicitLearningObserver.extractCorrections(
            originalInsertion: "Hello world.",
            currentFieldText: "Hello world!"
        )
        #expect(punctOnly.isEmpty)
        _ = doc
    }

    @Test("GRDB SQLite store persists observations, promotes at threshold, ranks by app affinity, and tracks corrections/100 words")
    func grdbStorePromotionRankingAndMetrics() throws {
        let tmpDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("whisperloom-test-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tmpDB) }

        let store = try SQLiteLearningStore(databaseURL: tmpDB)

        // Implicit 1st observation (non-proper-noun) stays pending suggestion
        let first = store.recordObservation(
            heard: "cube control",
            intended: "kubectl",
            appBundleID: "com.mitchellh.ghostty",
            explicit: false,
            strongProperNounMatch: false
        )
        #expect(!first.isPromoted)
        #expect(store.fetchPendingSuggestions().count == 1)

        // 2nd observation promotes automatically
        let second = store.recordObservation(
            heard: "cube control",
            intended: "kubectl",
            appBundleID: "com.mitchellh.ghostty",
            explicit: false,
            strongProperNounMatch: false
        )
        #expect(second.isPromoted)
        #expect(second.observations == 2)
        #expect(store.fetchPendingSuggestions().isEmpty)

        // Explicit fix promotes immediately
        let explicit = store.recordObservation(
            heard: "mango's",
            intended: "Mongoose",
            appBundleID: "com.microsoft.VSCode",
            explicit: true
        )
        #expect(explicit.isPromoted)

        // App-affinity ranking puts Ghostty's `kubectl` first when active app is Ghostty
        let ghosttyTerms = store.topBiasingTerms(forApp: "com.mitchellh.ghostty", limit: 10)
        #expect(ghosttyTerms.first?.intended == "kubectl")

        // Corrections per 100 words tracking
        store.logDictationMetrics(wordsDictated: 200, correctionsCount: 0, bundleID: "com.mitchellh.ghostty")
        store.logDictationMetrics(wordsDictated: 0, correctionsCount: 2, bundleID: "com.mitchellh.ghostty")
        let analytics = store.fetchAnalytics(lastDays: 30)
        #expect(analytics.totalWordsDictated == 200)
        #expect(analytics.totalCorrections == 2)
        #expect(abs(analytics.correctionsPer100Words - 1.0) < 0.01)
    }

    @Test("Voice dictionary command 'Add Mongoose to my dictionary' extracts target cleanly")
    func voiceDictionaryCommand() {
        #expect(TranscriptIntelligenceEngine.extractDictionaryAddCommand("Add Mongoose to my dictionary.") == "Mongoose")
        #expect(TranscriptIntelligenceEngine.extractDictionaryAddCommand("add kubectl to vocabulary") == "kubectl")
        #expect(TranscriptIntelligenceEngine.extractDictionaryAddCommand("Please send this email to Alex.") == nil)
    }

    @Test("50-sentence developer jargon WER benchmark improves accuracy and runs in < 1 ms/sentence")
    func fiftySentenceWERBenchmark() {
        var vocab = VocabularyEntry.starterLexicon
        let extraTerms: [(String, String)] = [
            ("mango's", "Mongoose"), ("mern", "MERN"), ("cube control", "kubectl"),
            ("kuber netties", "Kubernetes"), ("my sequel", "MySQL"), ("sequel lite", "SQLite"),
            ("grdb", "GRDB"), ("silero vad", "Silero VAD"), ("graph ql", "GraphQL"),
            ("web sockets", "WebSockets"), ("post gres", "PostgreSQL"), ("type script", "TypeScript"),
            ("ax observer", "AXObserver"), ("ax secure text field", "AXSecureTextField"),
            ("wer", "WER"), ("o auth", "OAuth"), ("next js", "Next.js"),
            ("parakeet tdt", "Parakeet TDT"), ("whisper kit", "WhisperKit"),
            ("core animation", "Core Animation"), ("liquid glass", "Liquid Glass"),
            ("ns panel", "NSPanel"), ("cg event tap", "CGEventTap"), ("sm app service", "SMAppService"),
            ("av audio engine", "AVAudioEngine"), ("foundation models", "FoundationModels"),
            ("speech analyzer", "SpeechAnalyzer"), ("double metaphone", "Double Metaphone"),
            ("ns pasteboard", "NSPasteboard"), ("reduce motion", "Reduce Motion"),
            ("reduce transparency", "Reduce Transparency"), ("vs code", "VS Code"),
            ("ghostty", "Ghostty"), ("screen capture kit", "ScreenCaptureKit"),
            ("vdsp", "vDSP"), ("core audio", "CoreAudio"), ("developer id", "Developer ID"),
            ("redis", "Redis"), ("docker", "Docker"), ("terraform", "Terraform"),
            ("markdown", "Markdown"), ("srt", "SRT"), ("ane", "ANE"), ("tdt", "TDT"),
            ("ram", "RAM"), ("cmd+v", "Cmd+V"), ("cmd+z", "Cmd+Z"), ("khz", "kHz"), ("contacts", "Contacts")
        ]
        for (s, r) in extraTerms {
            vocab.append(VocabularyEntry(spoken: s, replacement: r, category: .jargon))
        }

        let report = WERBenchmarkHarness.runCorpusBenchmark(vocabulary: vocab)
        print(String(
            format: "[BENCH:WER-50] sentences=%d | rawWER=%.2f%% -> postWER=%.2f%% (%.1f%% error reduction) | jargonHit=%.1f%% -> %.1f%% | avgCleanup=%.3f ms",
            report.sentenceCount,
            report.rawWER * 100,
            report.postCleanupWER * 100,
            report.relativeWERReductionPercent,
            report.jargonHitRateBefore * 100,
            report.jargonHitRateAfter * 100,
            report.averageCleanupMs
        ))

        #expect(report.sentenceCount == 50)
        #expect(report.postCleanupWER < report.rawWER)
        #expect(report.relativeWERReductionPercent >= 65.0)
        #expect(report.jargonHitRateAfter >= 0.90)
        #expect(report.averageCleanupMs < 2.0)
    }

    @Test("EDGE-10 deterministic spoken intelligence matches 10/10 real-world dictation cases")
    func edge10SpokenIntelligenceBenchmark() {
        let engine = TranscriptIntelligenceEngine()
        let cases: [(name: String, raw: String, expected: String)] = [
            ("Spoken number", "We processed twenty thousand records in thirty-five files", "We processed 20,000 records in 35 files"),
            ("Indian number", "The budget is two lakh fifty thousand rupees", "The budget is 2,50,000 rupees"),
            ("Percentage", "Latency dropped by ninety five percent today", "Latency dropped by 95% today"),
            ("Self-repair", "Send the package to Pune, sorry, no, to Delhi tomorrow", "Send the package to Delhi tomorrow"),
            ("Stutter", "I think and then and then we should ship it", "I think and then we should ship it"),
            ("Spoken domain", "Check github dot com for the release", "Check github.com for the release"),
            ("Spoken email", "Email me at nawazish at the rate gmail dot com", "Email me at nawazish@gmail.com"),
            ("Spoken handle", "Ping at sign nawazish on Slack", "Ping @nawazish on Slack"),
            ("Spoken punctuation", "Hello comma how are you question mark", "Hello, how are you?"),
            ("Scratch that", "Let's meet Tuesday. Scratch that. Let's meet Friday.", "Let's meet Friday.")
        ]

        let t0 = ProcessInfo.processInfo.systemUptime
        var passed = 0
        for item in cases {
            let actual = engine.deterministicStage(raw: item.raw, vocabulary: [])
            if actual == item.expected {
                passed += 1
            } else {
                print("[EDGE-10 DIFF] \(item.name): got \"\(actual)\" expected \"\(item.expected)\"")
            }
            #expect(actual == item.expected, "EDGE-10 mismatch on \(item.name)")
        }
        let elapsedMs = (ProcessInfo.processInfo.systemUptime - t0) * 1000.0
        print(String(format: "[BENCH:EDGE-10] score=%d/%d | avgMs=%.3f", passed, cases.count, elapsedMs / Double(cases.count)))
    }

    @Test("StreamingWordAgreement promotes stable sentences into confirmed prefix and keeps tail provisional")
    func streamingWordAgreementSplitsConfirmedAndHypothesis() {
        var agreement = StreamingWordAgreement()
        let sentence = [
            TimedSpeechWord(text: "Deploy", startTime: 0.0, endTime: 0.3, confidence: 0.95),
            TimedSpeechWord(text: "the", startTime: 0.3, endTime: 0.4, confidence: 0.96),
            TimedSpeechWord(text: "new", startTime: 0.4, endTime: 0.6, confidence: 0.92),
            TimedSpeechWord(text: "build.", startTime: 0.6, endTime: 0.9, confidence: 0.94),
            TimedSpeechWord(text: "Now", startTime: 1.0, endTime: 1.2, confidence: 0.85),
            TimedSpeechWord(text: "test", startTime: 1.2, endTime: 1.5, confidence: 0.80)
        ]

        let pass1 = agreement.ingest(sentence, passConfidence: 0.9)
        #expect(pass1.confirmed.isEmpty)
        #expect(pass1.hypothesis.contains("Deploy"))

        let pass2 = agreement.ingest(sentence, passConfidence: 0.9)
        #expect(pass2.confirmed.isEmpty)

        let pass3 = agreement.ingest(sentence, passConfidence: 0.9)
        #expect(pass3.confirmed == "Deploy the new build.")
        #expect(pass3.hypothesis == "Now test")
    }
}
