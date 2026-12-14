import Foundation
import Testing
@testable import WhisperloomCore

@Suite("WhisperloomCore Engineering Verification")
struct WhisperloomCoreTests {
    let engine = TranscriptIntelligenceEngine()

    @Test("Purges <unk> and ASR control artifacts completely")
    func purgesUnkAndControlTokens() {
        let raw = "And it should not be bloated <unk>less RAM, less CPU, GPU<unk> [BLANK_AUDIO] <|nospeech|>"
        let out = engine.deterministicStage(raw: raw, vocabulary: VocabularyEntry.starterLexicon)
        #expect(!out.lowercased().contains("unk"))
        #expect(!out.lowercased().contains("blank_audio"))
        #expect(out == "And it should not be bloated less RAM, less CPU, GPU")
    }

    @Test("Fixes punctuation collisions and starter lexicon replacements")
    func fixesPunctuationAndLexicon() {
        let raw = "unoptimized on mlx silicon.And stop ramp bloating like granula or vibecoated apps !"
        let out = engine.deterministicStage(raw: raw, vocabulary: VocabularyEntry.starterLexicon)
        #expect(out == "Unoptimized on MLX silicon. And stop RAM bloating like Granola or vibe-coded apps!")
    }

    @Test("Executes spoken 'scratch that' and 'new line' layout commands")
    func appliesSpokenEditingCommands() {
        let raw = "let us ship Tuesday. scratch that let us ship Thursday new line see you then"
        let out = engine.deterministicStage(raw: raw, vocabulary: [])
        #expect(out == "Let us ship Thursday\nsee you then")
    }

    @Test("Harvests live AX code symbols and resolves spoken identifiers in code editors")
    func harvestsAndResolvesCodeSymbols() {
        let editorBuffer = """
        final class BarkSpectrumAnalyzer {
            let capture = AudioRingCapture()
            var max_frame_count = 1024
        }
        """
        let symbols = AXContextHarvester.harvestCodeIdentifiers(from: editorBuffer)
        #expect(symbols.contains("BarkSpectrumAnalyzer"))
        #expect(symbols.contains("AudioRingCapture"))
        #expect(symbols.contains("max_frame_count"))

        let raw = "refactor bark spectrum analyzer and max frame count"
        let out = engine.deterministicStage(
            raw: raw,
            vocabulary: [],
            harvestedSymbols: symbols,
            isCodeContext: true
        )
        #expect(out == "refactor BarkSpectrumAnalyzer and max_frame_count")
    }

    @Test("Anti-hallucination guardrail blocks conversational answers while permitting self-corrections")
    func antiHallucinationGuardrail() {
        let question = "What time is our architecture review meeting tomorrow afternoon?"
        let hallucinatedAnswer = "I don't have access to your calendar to check your meeting time."
        #expect(!TranscriptIntelligenceEngine.passesAntiHallucinationGuardrail(
            original: question,
            candidate: hallucinatedAnswer
        ))

        let preambleLeak = "Sure, here is the cleaned text: What time is our architecture review meeting tomorrow afternoon?"
        #expect(!TranscriptIntelligenceEngine.passesAntiHallucinationGuardrail(
            original: question,
            candidate: preambleLeak
        ))

        let legitimateEdit = "Let's meet at 3 PM, actually wait make that 4 PM tomorrow."
        let cleanedEdit = "Let's meet at 4 PM tomorrow."
        #expect(TranscriptIntelligenceEngine.passesAntiHallucinationGuardrail(
            original: legitimateEdit,
            candidate: cleanedEdit
        ))
    }

    @Test("Caret-aware smart spacing prevents period-word collisions without adding stray spaces")
    func caretSmartSpacing() {
        #expect(TranscriptIntelligenceEngine.applyCaretSmartSpacing(
            text: "And also the quality.",
            precedingCharacter: ".",
            isCodeContext: false
        ) == " And also the quality.")

        #expect(TranscriptIntelligenceEngine.applyCaretSmartSpacing(
            text: "First line",
            precedingCharacter: "\n",
            isCodeContext: false
        ) == "First line")

        #expect(TranscriptIntelligenceEngine.applyCaretSmartSpacing(
            text: "arg1",
            precedingCharacter: "(",
            isCodeContext: true
        ) == "arg1")
    }

    @Test("Infers adaptive vocabulary corrections when user edits a misheard word in History")
    func infersAdaptiveVocabulary() {
        let pair = AtomicPasteEngine.inferLearnedVocabulary(
            original: "It should be better than Granula on Apple Silicon.",
            corrected: "It should be better than Granola on Apple Silicon."
        )
        #expect(pair?.spoken == "Granula")
        #expect(pair?.replacement == "Granola")
    }

    @Test("24-band vDSP Bark spectrum analyzer produces normalized finite formant levels")
    func barkSpectrumAnalyzerProducesValidFormants() {
        let analyzer = BarkSpectrumAnalyzer()
        let count = 1024
        let sampleRate: Float = 16_000
        var sine = [Float](repeating: 0, count: count)
        for i in 0..<count {
            sine[i] = 0.35 * sinf(2.0 * .pi * 440.0 * Float(i) / sampleRate)
        }
        let result = sine.withUnsafeBufferPointer { ptr in
            analyzer.process(samples: ptr.baseAddress!, frameCount: count, sampleRate: sampleRate)
        }
        #expect(result.bands.count == 24)
        #expect(result.rmsLevel > 0.2 && result.rmsLevel <= 1.0)
        #expect(result.bands.allSatisfy { $0.isFinite && $0 >= 0.04 && $0 <= 1.0 })
    }
}
