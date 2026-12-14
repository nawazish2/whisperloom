import Foundation

/// Double Metaphone phonetic encoder, consonant-skeleton matcher, and Levenshtein similarity engine.
/// Powers Whisperloom's correction-vs-rewrite filter and safe phonetic post-correction for single words and n-grams.
public enum DoubleMetaphone {
    public struct PhoneticCode: Equatable, Hashable, Sendable {
        public let primary: String
        public let alternate: String
    }

    /// Computes primary and alternate phonetic keys (up to 6 phonetic symbols for multi-syllable jargon accuracy).
    public static func encode(_ input: String, maxLength: Int = 6) -> PhoneticCode {
        let cleaned = input
            .uppercased()
            .unicodeScalars
            .filter { CharacterSet.letters.contains($0) }
            .map { Character($0) }

        guard !cleaned.isEmpty else { return PhoneticCode(primary: "", alternate: "") }

        let chars = cleaned
        let count = chars.count
        var primary = ""
        var alternate = ""
        var i = 0

        func at(_ idx: Int) -> Character {
            (idx >= 0 && idx < count) ? chars[idx] : " "
        }
        func slice(_ start: Int, _ len: Int) -> String {
            guard start >= 0, start + len <= count else { return "" }
            return String(chars[start..<(start + len)])
        }
        func isVowel(_ ch: Character) -> Bool {
            ch == "A" || ch == "E" || ch == "I" || ch == "O" || ch == "U" || ch == "Y"
        }
        func add(_ p: String, _ a: String? = nil) {
            primary += p
            alternate += (a ?? p)
        }

        // Skip silent initial prefixes
        let start2 = slice(0, 2)
        if ["GN", "KN", "PN", "WR", "PS"].contains(start2) {
            i = 1
        }
        if at(0) == "X" {
            add("S")
            i = 1
        }

        while i < count && (primary.count < maxLength || alternate.count < maxLength) {
            let ch = at(i)
            switch ch {
            case "A", "E", "I", "O", "U", "Y":
                if i == 0 { add("A") }
                i += 1

            case "B":
                add("P")
                i += (at(i + 1) == "B") ? 2 : 1

            case "C":
                if slice(i, 2) == "CH" {
                    add("X", "K")
                    i += 2
                } else if slice(i, 2) == "CI" || slice(i, 2) == "CE" || slice(i, 2) == "CY" {
                    add("S")
                    i += 1
                } else if slice(i, 2) == "CK" || slice(i, 2) == "CQ" {
                    add("K")
                    i += 2
                } else {
                    add("K")
                    i += (at(i + 1) == "C") ? 2 : 1
                }

            case "D":
                if slice(i, 2) == "DG" && ["E", "I", "Y"].contains(String(at(i + 2))) {
                    add("J")
                    i += 2
                } else {
                    add("T")
                    i += (at(i + 1) == "D" || at(i + 1) == "T") ? 2 : 1
                }

            case "F":
                add("F")
                i += (at(i + 1) == "F") ? 2 : 1

            case "G":
                if at(i + 1) == "H" {
                    if i > 0 && !isVowel(at(i - 1)) {
                        add("K")
                    } else if i == 0 {
                        add(at(i + 2) == "I" ? "J" : "K")
                    }
                    i += 2
                } else if at(i + 1) == "N" && i == 0 {
                    i += 1
                } else if ["E", "I", "Y"].contains(String(at(i + 1))) {
                    add("J", "K")
                    i += 1
                } else {
                    add("K")
                    i += (at(i + 1) == "G") ? 2 : 1
                }

            case "H":
                if (i == 0 || isVowel(at(i - 1))) && isVowel(at(i + 1)) {
                    add("H")
                    i += 2
                } else {
                    i += 1
                }

            case "J":
                add("J", "H")
                i += (at(i + 1) == "J") ? 2 : 1

            case "K":
                add("K")
                i += (at(i + 1) == "K") ? 2 : 1

            case "L":
                add("L")
                i += (at(i + 1) == "L") ? 2 : 1

            case "M":
                add("M")
                i += (at(i + 1) == "M") ? 2 : 1

            case "N":
                add("N")
                i += (at(i + 1) == "N") ? 2 : 1

            case "P":
                if at(i + 1) == "H" {
                    add("F")
                    i += 2
                } else {
                    add("P")
                    i += (at(i + 1) == "P" || at(i + 1) == "B") ? 2 : 1
                }

            case "Q":
                add("K")
                i += (at(i + 1) == "Q") ? 2 : 1

            case "R":
                add("R")
                i += (at(i + 1) == "R") ? 2 : 1

            case "S":
                if slice(i, 2) == "SH" {
                    add("X")
                    i += 2
                } else if slice(i, 3) == "SCH" {
                    add("SK", "X")
                    i += 3
                } else if slice(i, 2) == "SC" && ["I", "E", "Y"].contains(String(at(i + 2))) {
                    add("S")
                    i += 2
                } else {
                    add("S")
                    i += (at(i + 1) == "S" || at(i + 1) == "Z") ? 2 : 1
                }

            case "T":
                if slice(i, 2) == "TH" {
                    add("0", "T")
                    i += 2
                } else if slice(i, 4) == "TION" || slice(i, 4) == "TIA " {
                    add("X")
                    i += 3
                } else {
                    add("T")
                    i += (at(i + 1) == "T" || at(i + 1) == "D") ? 2 : 1
                }

            case "V":
                add("F")
                i += (at(i + 1) == "V") ? 2 : 1

            case "W":
                if isVowel(at(i + 1)) {
                    add("A", "F")
                }
                i += 1

            case "X":
                add("KS")
                i += (at(i + 1) == "X") ? 2 : 1

            case "Z":
                add("S")
                i += (at(i + 1) == "Z") ? 2 : 1

            default:
                i += 1
            }
        }

        return PhoneticCode(
            primary: String(primary.prefix(maxLength)),
            alternate: String(alternate.prefix(maxLength))
        )
    }

    /// Computes normalized similarity in `[0, 1]` between two strings using Levenshtein edit distance.
    public static func characterSimilarity(_ a: String, _ b: String) -> Double {
        let lhs = Array(a.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        let rhs = Array(b.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        if lhs.isEmpty && rhs.isEmpty { return 1.0 }
        let maxLen = max(lhs.count, rhs.count)
        guard maxLen > 0 else { return 0 }
        let dist = levenshtein(lhs, rhs)
        return max(0, 1.0 - (Double(dist) / Double(maxLen)))
    }

    /// Scores how likely `(heard -> intended)` is a genuine speech recognition correction vs a semantic rewrite.
    /// Supports both single words ("mango's -> Mongoose", "granula -> Granola") and multi-word n-grams
    /// ("my sequel -> MySQL", "cube control -> kubectl", "post gres -> Postgres").
    public static func phoneticCorrectionScore(heard: String, intended: String) -> Double {
        let normHeard = normalizeForPhonetics(heard)
        let normIntended = normalizeForPhonetics(intended)
        guard !normHeard.isEmpty, !normIntended.isEmpty else { return 0 }
        if normHeard == normIntended { return 0 } // Pure punctuation/casing difference, not phonetic correction

        // Expand common tech abbreviations in intended ("SQL" -> "sequel", "ctl" -> "control") for n-gram comparison
        let expandedIntended = expandSpokenTechRoots(normIntended)

        let codeH = encode(normHeard, maxLength: 8)
        let codeI = encode(normIntended, maxLength: 8)
        let codeExp = encode(expandedIntended, maxLength: 8)

        let phoneticScores: [Double] = [
            characterSimilarity(codeH.primary, codeI.primary),
            characterSimilarity(codeH.primary, codeI.alternate),
            characterSimilarity(codeH.alternate, codeI.primary),
            characterSimilarity(codeH.primary, codeExp.primary),
            characterSimilarity(codeH.alternate, codeExp.primary)
        ]
        let bestPhonetic = phoneticScores.max() ?? 0
        let charSim = max(
            characterSimilarity(normHeard, normIntended),
            characterSimilarity(normHeard, expandedIntended)
        )

        // Weighted blend emphasizing phonetic likeness so "my sequel -> MySQL" and "mango's -> Mongoose" score high,
        // while semantic rewrites ("good -> excellent", "meeting -> conference") score near zero.
        return bestPhonetic * 0.72 + charSim * 0.28
    }

    public static func isLikelyPhoneticCorrection(heard: String, intended: String, threshold: Double = 0.56) -> Bool {
        phoneticCorrectionScore(heard: heard, intended: intended) >= threshold
    }

    /// Very common English words that must NEVER be phonetically replaced by post-correction to avoid false positives.
    public static let protectedCommonWords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "from", "have", "were", "been",
        "they", "their", "there", "what", "when", "where", "which", "while", "about",
        "would", "could", "should", "will", "just", "like", "more", "some", "into",
        "over", "also", "back", "only", "make", "made", "take", "took", "good", "well",
        "very", "much", "most", "time", "year", "work", "need", "want", "know", "think",
        "right", "still", "after", "first", "other", "than", "then", "them", "these",
        "those", "your", "our", "you", "are", "was", "not", "but", "all", "can", "had"
    ]

    private static func normalizeForPhonetics(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "'s", with: "s")
            .replacingOccurrences(of: "’s", with: "s")
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private static func expandSpokenTechRoots(_ s: String) -> String {
        var out = s
        let expansions: [(String, String)] = [
            ("sql", "sequel"),
            ("ctl", "control"),
            ("kube", "cube"),
            ("cli", "clee"),
            ("api", "aypeeeye"),
            ("ui", "youeye"),
            ("db", "deebee")
        ]
        for (short, spoken) in expansions {
            if out.contains(short) {
                out = out.replacingOccurrences(of: short, with: spoken)
            }
        }
        return out
    }

    private static func levenshtein<T: Equatable>(_ a: [T], _ b: [T]) -> Int {
        let m = a.count
        let n = b.count
        if m == 0 { return n }
        if n == 0 { return m }

        var prev = Array(0...n)
        var curr = [Int](repeating: 0, count: n + 1)

        for i in 1...m {
            curr[0] = i
            for j in 1...n {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(
                    prev[j] + 1,
                    curr[j - 1] + 1,
                    prev[j - 1] + cost
                )
            }
            swap(&prev, &curr)
        }
        return prev[n]
    }
}
