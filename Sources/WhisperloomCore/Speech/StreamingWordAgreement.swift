import Foundation

/// A single recognized word with audio timestamps and token confidence.
public struct TimedSpeechWord: Sendable, Equatable {
    private static let sentenceEnders: Set<Character> = [".", "!", "?", ";"]

    public let text: String
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let confidence: Float

    public init(text: String, startTime: TimeInterval, endTime: TimeInterval, confidence: Float = 1.0) {
        self.text = text
        self.startTime = startTime
        self.endTime = endTime
        self.confidence = confidence
    }

    public var normalized: String {
        Self.normalize(text)
    }

    public var sentenceEnder: Character? {
        guard let last = text.last, Self.sentenceEnders.contains(last) else { return nil }
        return last
    }

    public static func normalize(_ text: String) -> String {
        String(
            text.lowercased()
                .replacingOccurrences(of: "-", with: " ")
                .filter { $0.isLetter || $0.isNumber || $0.isWhitespace }
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Live streaming transcript split into stable `confirmed` text and active `hypothesis` tail.
public struct LiveTranscriptParts: Sendable, Equatable {
    public var confirmed: String
    public var hypothesis: String

    public init(confirmed: String = "", hypothesis: String = "") {
        self.confirmed = confirmed
        self.hypothesis = hypothesis
    }

    public var isEmpty: Bool {
        confirmed.isEmpty && hypothesis.isEmpty
    }

    public var combined: String {
        if confirmed.isEmpty { return hypothesis }
        if hypothesis.isEmpty { return confirmed }
        return "\(confirmed) \(hypothesis)"
    }
}

/// Confirms stable sentences once consecutive progressive ASR passes agree on a prefix,
/// separating settled text from the provisional tail for smooth flicker-free live previews.
public struct StreamingWordAgreement: Sendable {
    public static let confirmationsRequired = 2
    public static let minimumWordsToConfirm = 4
    public static let minimumWordConfidence: Float = 0.55

    private var confirmedWords: [TimedSpeechWord] = []
    private var previousHypothesis: [TimedSpeechWord] = []
    private var agreementStreak = 0
    private var hasSeenFirstPass = false

    public private(set) var confirmedEndTime: TimeInterval = 0
    public private(set) var hypothesisStartTime: TimeInterval = 0

    public init() {}

    public var seekTime: TimeInterval {
        hypothesisStartTime > 0 ? hypothesisStartTime : confirmedEndTime
    }

    public mutating func reset() {
        confirmedWords.removeAll(keepingCapacity: true)
        previousHypothesis.removeAll(keepingCapacity: true)
        agreementStreak = 0
        hasSeenFirstPass = false
        confirmedEndTime = 0
        hypothesisStartTime = 0
    }

    public mutating func ingest(_ passWords: [TimedSpeechWord], passConfidence: Float = 1.0) -> LiveTranscriptParts {
        guard !passWords.isEmpty else {
            return makeParts(hypothesis: previousHypothesis)
        }

        if !hasSeenFirstPass {
            hasSeenFirstPass = true
            previousHypothesis = passWords
            return makeParts(hypothesis: passWords)
        }

        if passConfidence < 0.15 {
            agreementStreak = 0
            previousHypothesis = passWords
            return makeParts(hypothesis: passWords)
        }

        let prior = previousHypothesis
        let agreedPrefixCount = zip(passWords, prior).prefix { $0.normalized == $1.normalized }.count
        previousHypothesis = passWords

        guard agreedPrefixCount >= Self.minimumWordsToConfirm else {
            agreementStreak = 0
            return makeParts(hypothesis: passWords)
        }

        agreementStreak += 1
        let maxConfirmable = min(agreedPrefixCount, passWords.count - 1)
        guard agreementStreak >= Self.confirmationsRequired,
              maxConfirmable >= Self.minimumWordsToConfirm,
              let cut = bestCutIndex(in: passWords.prefix(maxConfirmable)),
              passWords.prefix(cut).suffix(2).allSatisfy({ $0.confidence >= Self.minimumWordConfidence }) else {
            return makeParts(hypothesis: passWords)
        }

        let newlyConfirmed = Array(passWords.prefix(cut))
        let remaining = Array(passWords.dropFirst(cut))
        confirmedWords.append(contentsOf: newlyConfirmed)
        confirmedEndTime = newlyConfirmed.last?.endTime ?? confirmedEndTime
        hypothesisStartTime = remaining.first?.startTime ?? confirmedEndTime
        previousHypothesis = remaining
        agreementStreak = remaining.isEmpty ? 0 : 1
        hasSeenFirstPass = !remaining.isEmpty
        return makeParts(hypothesis: remaining)
    }

    private func bestCutIndex(in prefix: ArraySlice<TimedSpeechWord>) -> Int? {
        // Prefer cutting cleanly at a sentence boundary
        if let sentenceIdx = prefix.indices.last(where: { prefix[$0].sentenceEnder != nil }),
           sentenceIdx + 1 >= Self.minimumWordsToConfirm {
            return sentenceIdx + 1
        }
        // Otherwise if the agreed prefix grows long (>= 8 words), confirm earlier stable words so the live preview stays crisp
        if prefix.count >= 8 {
            return prefix.count - 2
        }
        return nil
    }

    private func makeParts(hypothesis: [TimedSpeechWord]) -> LiveTranscriptParts {
        LiveTranscriptParts(
            confirmed: confirmedWords.map(\.text).joined(separator: " "),
            hypothesis: hypothesis.map(\.text).joined(separator: " ")
        )
    }
}
