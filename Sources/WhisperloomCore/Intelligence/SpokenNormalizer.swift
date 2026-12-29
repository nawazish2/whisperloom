import Foundation

/// Sub-millisecond deterministic spoken-dictation normalizer.
/// Handles spoken numbers (including Indian lakh/crore), percentages, spoken domains/emails/handles,
/// spoken punctuation, self-repair clauses ("to Pune, sorry, no, to Delhi"), stutters, and fillers
/// with zero LLM latency and zero network calls.
public enum SpokenNormalizer {
    private enum NumKind { case unit, teen, tens, hundred, scale, andWord }
    private typealias NumWord = (value: Int, kind: NumKind)

    private static let numLexicon: [String: NumWord] = [
        "zero": (0, .unit), "oh": (0, .unit), "one": (1, .unit), "two": (2, .unit), "three": (3, .unit),
        "four": (4, .unit), "five": (5, .unit), "six": (6, .unit), "seven": (7, .unit), "eight": (8, .unit), "nine": (9, .unit),
        "ten": (10, .teen), "eleven": (11, .teen), "twelve": (12, .teen), "thirteen": (13, .teen), "fourteen": (14, .teen),
        "fifteen": (15, .teen), "sixteen": (16, .teen), "seventeen": (17, .teen), "eighteen": (18, .teen), "nineteen": (19, .teen),
        "twenty": (20, .tens), "thirty": (30, .tens), "forty": (40, .tens), "fifty": (50, .tens),
        "sixty": (60, .tens), "seventy": (70, .tens), "eighty": (80, .tens), "ninety": (90, .tens),
        "hundred": (100, .hundred), "thousand": (1_000, .scale), "million": (1_000_000, .scale),
        "billion": (1_000_000_000, .scale), "trillion": (1_000_000_000_000, .scale),
        "lakh": (100_000, .scale), "lakhs": (100_000, .scale), "crore": (10_000_000, .scale), "crores": (10_000_000, .scale),
    ]

    private static let indianScales: Set<String> = ["lakh", "lakhs", "crore", "crores"]
    private static let numFollows: [NumKind?: Set<NumKind>] = [
        nil: [.unit, .teen, .tens],
        .unit: [.hundred, .scale],
        .teen: [.hundred, .scale],
        .tens: [.unit, .hundred, .scale],
        .hundred: [.unit, .teen, .tens, .scale, .andWord],
        .scale: [.unit, .teen, .tens, .andWord],
        .andWord: [.unit, .teen, .tens],
    ]
    private static let ordinals: Set<String> = [
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
        "eleventh", "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth",
        "twentieth", "thirtieth", "fortieth", "fiftieth", "sixtieth", "seventieth", "eightieth", "ninetieth",
        "hundredth", "thousandth", "millionth", "billionth", "trillionth",
    ]
    private static let numberAnchors: Set<String> = ["number", "pr", "issue", "ticket", "port", "version"]
    private static let numberSuffixes: [([String], String)] = [
        (["percent"], "%"), (["percentage"], "%"), (["per", "cent"], "%"), (["k"], "K"),
    ]

    private static let fillers: Set<String> = ["uh", "uhh", "uhm", "um", "umm", "er", "erm", "hm", "hmm", "mm", "mmm"]
    private static let keptDoubles: Set<String> = ["that", "had", "is", "very", "really", "long", "bye", "no", "ha"]
    private static let repairCues: [[String]] = [["sorry"], ["no"], ["wait"], ["oops"], ["actually"], ["i", "mean"]]
    private static let correctingCues: Set<[String]> = [["no"], ["i", "mean"]]
    private static let subjectPronouns: Set<String> = ["i", "we", "you", "he", "she", "it", "they"]
    private static let repairPrepositions: Set<String> = ["in", "at", "on", "from", "near", "into", "by", "with", "to"]
    private static let apologyLeads: Set<String> = ["so", "very", "really", "too", "am", "i'm", "i’m", "was", "were", "is", "are", "feel", "felt"]
    private static let sentenceEnders: Set<Character> = [".", "?", "!"]
    private static let terminators: Set<Character> = [".", "?", "!", "…"]
    private static let clauseBreaks: Set<Character> = [".", "?", "!", "…", ","]

    private static let topLevelDomains: Set<String> = ["com", "org", "net", "io", "ai", "edu", "gov"]
    private static let wordLikeDomains: Set<String> = ["in", "me", "co", "app", "dev"]
    private static let edgePunctuation = CharacterSet(charactersIn: ".,!?;:…\"“”")
    private static let nounMarkers: Set<String> = ["a", "an", "the", "this", "that", "oxford", "serial"]
    private static let requestVerbs: Set<String> = ["add", "insert", "put"]
    private static let apologies: Set<String> = ["sorry", "oops", "wait"]
    private static let functionWords: Set<String> = [
        "of", "is", "was", "are", "we", "you", "they", "it", "for", "and", "to", "the", "a", "an", "per", "which", "that",
    ]
    private static let alwaysPunctuation: [([String], String)] = [
        (["exclamation", "mark"], "!"), (["exclamation", "point"], "!"), (["exclamatory", "mark"], "!"),
        (["question", "mark"], "?"), (["full", "stop"], "."), (["semicolon"], ";"), (["comma"], ","),
    ]
    private static let requestedPunctuation: [([String], String)] = [
        (["period"], "."), (["colon"], ":"), (["dash"], " -"), (["hyphen"], "-"),
    ]
    private enum SymbolAttachment { case handle, number, none }
    private static let spokenSymbols: [(words: [String], symbol: String, attachment: SymbolAttachment)] = [
        (["at", "the", "rate"], "@", .handle), (["at", "sign"], "@", .handle), (["at", "symbol"], "@", .handle), (["@"], "@", .handle),
        (["hash", "tag"], "#", .handle), (["hashtag"], "#", .handle), (["hash", "sign"], "#", .none), (["hash", "symbol"], "#", .none),
        (["hash"], "#", .number), (["percent", "sign"], "%", .none), (["percentage", "sign"], "%", .none),
        (["percent"], "%", .none), (["percentage"], "%", .none),
    ]

    // MARK: - Full Deterministic Normalization Pass

    /// Runs filler/repair/stutter cleanup, spoken-number conversion (with Indian grouping),
    /// spoken domain/email/handle joining, and spoken punctuation/editing commands.
    public static func normalize(_ input: String, convertNumbers: Bool = true) -> String {
        let cleaned = cleanDisfluencies(input)
        return applySpokenCommandsAndSymbols(cleaned, convertNumbers: convertNumbers)
    }

    // MARK: - 1. Fillers, Self-Repairs, and Stutters

    private struct CleanToken {
        var word: String
        var trailing: String
    }

    public static func cleanDisfluencies(_ text: String) -> String {
        let ranges = text.ranges(of: /[\p{L}\p{M}\p{N}_'’-]+/)
        guard !ranges.isEmpty else { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let ends = ranges.dropFirst().map(\.lowerBound) + [text.endIndex]
        let tokens = zip(ranges, ends).map {
            CleanToken(word: String(text[$0]), trailing: String(text[$0.upperBound..<$1]))
        }
        let leading = text[..<ranges[0].lowerBound]
        let processed = removeStutters(resolveRepairs(removeFillers(tokens)))
        var rebuilt = String(leading) + processed.map { $0.word + $0.trailing }.joined()
        rebuilt = rebuilt.replacing(/\ {2,}/, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if rebuilt.hasSuffix(",") { rebuilt.removeLast() }
        return rebuilt.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removeFillers(_ tokens: [CleanToken]) -> [CleanToken] {
        var kept: [CleanToken] = []
        var capitalizeNext = false
        var skip = 0
        for (i, var token) in tokens.enumerated() {
            if skip > 0 { skip -= 1; continue }
            let lower = token.word.lowercased()
            let followsNum = i > 0 && tokens[i - 1].word.allSatisfy(\.isNumber)
            var removed = 0
            if fillers.contains(lower), !(lower == "mm" && followsNum) {
                removed = 1
            } else if i + 1 < tokens.count,
                      lower == "you",
                      tokens[i + 1].word.lowercased() == "know",
                      token.trailing.allSatisfy(\.isWhitespace) {
                let prevTrail = kept.last?.trailing
                let nextTrail = tokens[i + 1].trailing
                let beforeOK = prevTrail.map { $0.contains(where: clauseBreaks.contains) } ?? true
                let afterOK = !nextTrail.contains("?") && (i + 2 == tokens.count || nextTrail.contains(where: clauseBreaks.contains))
                if beforeOK && afterOK { removed = 2 }
            }

            if removed > 0 {
                skip = removed - 1
                let removedTrailing = tokens[i + skip].trailing
                guard let prevTrailing = kept.last?.trailing else {
                    capitalizeNext = true
                    continue
                }
                capitalizeNext = prevTrailing.contains(where: sentenceEnders.contains)
                if removedTrailing.contains(where: terminators.contains), !prevTrailing.contains(where: terminators.contains) {
                    kept[kept.count - 1].trailing = removedTrailing
                } else if removed > 1, prevTrailing.contains(","), removedTrailing.contains(",") {
                    kept[kept.count - 1].trailing = prevTrailing.replacing(",", with: "")
                }
                continue
            }

            if capitalizeNext, token.word == token.word.lowercased(), let first = token.word.first {
                token.word = first.uppercased() + token.word.dropFirst()
            }
            capitalizeNext = false
            kept.append(token)
        }
        return kept
    }

    private static func resolveRepairs(_ tokens: [CleanToken]) -> [CleanToken] {
        var tokens = tokens
        var i = 1
        while i < tokens.count {
            let windowStart = max(0, i - 7)
            let searchEnd = max(windowStart, i - 1)
            let sentenceStart = (windowStart..<searchEnd).last { tokens[$0].trailing.contains(where: terminators.contains) }.map { $0 + 1 } ?? windowStart
            guard let onset = repairOnset(tokens, at: i),
                  let anchor = (sentenceStart..<i).last(where: { tokens[$0].word.lowercased() == tokens[onset].word.lowercased() }),
                  !subjectPronouns.contains(String(tokens[anchor].word.lowercased().prefix { $0 != "'" && $0 != "’" }))
                    || (onset + 1 < tokens.count && tokens[anchor + 1].word.lowercased() == tokens[onset + 1].word.lowercased()),
                  closesClause(tokens, from: onset, within: i - anchor + 1)
            else {
                i += 1
                continue
            }
            let anchorWasCapitalized = tokens[anchor].word.first?.isUppercase == true
            var replacementWord = tokens[onset].word
            if anchorWasCapitalized, let first = replacementWord.first, first.isLowercase {
                replacementWord = first.uppercased() + replacementWord.dropFirst()
            }
            tokens[anchor].word = replacementWord
            tokens[anchor].trailing = tokens[onset].trailing
            tokens.removeSubrange((anchor + 1)...onset)
            i = anchor + 1
        }
        return tokens
    }

    private static func closesClause(_ tokens: [CleanToken], from start: Int, within length: Int) -> Bool {
        tokens.count - start <= length || tokens[start...].prefix(length).contains { $0.trailing.contains(where: clauseBreaks.contains) }
    }

    private static func repairOnset(_ tokens: [CleanToken], at start: Int) -> Int? {
        var end = start
        var cues: [[String]] = []
        while let cue = repairCues.first(where: { cue in
            end + cue.count <= tokens.count && cue.indices.allSatisfy { tokens[end + $0].word.lowercased() == cue[$0] }
        }) {
            cues.append(cue)
            end += cue.count
        }
        guard end > start, end < tokens.count,
              !tokens[start..<end].contains(where: { $0.trailing.contains(where: terminators.contains) }) else {
            return nil
        }
        if cues == [["sorry"]] {
            let restart = tokens[end...].prefix(2).map { $0.word.lowercased() }
            return repairPrepositions.contains(restart[0]) && restart != ["in", "advance"] && !apologyLeads.contains(tokens[start - 1].word.lowercased()) ? end : nil
        }
        let setOff = tokens[start - 1].trailing.contains(where: clauseBreaks.contains) && (cues.count > 1 || tokens[end - 1].trailing.contains(","))
        let apologized = cues.count > 1 && cues.contains(["sorry"])
        return (setOff || apologized) && cues.contains(where: correctingCues.contains) ? end : nil
    }

    private static func removeStutters(_ tokens: [CleanToken]) -> [CleanToken] {
        var tokens = tokens
        var i = 0
        while i < tokens.count {
            guard let n = [3, 2, 1].first(where: { isStutterRepeat(tokens, at: i, length: $0) }) else {
                i += 1
                continue
            }
            tokens[i + n - 1].trailing = tokens[i + 2 * n - 1].trailing
            tokens.removeSubrange((i + n)..<(i + 2 * n))
        }
        return tokens
    }

    private static func isStutterRepeat(_ tokens: [CleanToken], at i: Int, length n: Int) -> Bool {
        guard i + 2 * n <= tokens.count else { return false }
        let span = tokens[i..<(i + 2 * n)]
        let same = (0..<n).allSatisfy { tokens[i + $0].word.lowercased() == tokens[i + n + $0].word.lowercased() }
        guard same, span.dropLast().allSatisfy({ $0.trailing.allSatisfy(\.isWhitespace) }) else { return false }
        for tok in span {
            let w = tok.word.lowercased()
            if w.contains(where: \.isNumber) || numLexicon[w] != nil || (n == 1 && keptDoubles.contains(w)) {
                return false
            }
        }
        if n == 2 {
            let atIdx = { (idx: Int) in tokens.indices.contains(idx) ? tokens[idx].word.lowercased() : "" }
            if (atIdx(i + 1) == "and" && atIdx(i + 4) == atIdx(i)) || (atIdx(i) == "and" && atIdx(i - 1) == atIdx(i + 1)) {
                return false
            }
        }
        return true
    }

    // MARK: - 2. Spoken Numbers (Standard + Indian Lakh/Crore + Percentages)

    private struct NumToken {
        let text: String
        let leading: String
        let core: String
        let trailing: String
        let key: String
        let words: [NumWord]?

        init(_ raw: Substring) {
            let isAlnum = { (c: Character) in c.isLetter || c.isNumber }
            let end = raw.lastIndex(where: isAlnum).map(raw.index(after:)) ?? raw.startIndex
            let start = raw[..<end].firstIndex(where: isAlnum) ?? end
            text = String(raw)
            leading = String(raw[..<start])
            core = String(raw[start..<end])
            trailing = String(raw[end...])
            key = core.lowercased()
            let parts = key.split(separator: "-", omittingEmptySubsequences: false)
            let resolved = parts.compactMap { SpokenNormalizer.numLexicon[String($0)] }
            words = resolved.count == parts.count ? resolved : nil
        }
    }

    private struct NumReading {
        var total = 0
        var group = 0
        var scale = Int.max
        var scales = 0
        var last: NumKind?

        var value: Int { total + group }

        mutating func read(_ word: NumWord) -> Bool {
            guard SpokenNormalizer.numFollows[last, default: []].contains(word.kind) else { return false }
            switch word.kind {
            case .unit, .teen, .tens:
                guard word.value > 0 || last == nil else { return false }
                group += word.value
            case .hundred:
                guard (1...99).contains(group) else { return false }
                group *= 100
            case .scale:
                guard group > 0, word.value < scale else { return false }
                total += group * word.value
                group = 0
                scale = word.value
                scales += 1
            case .andWord:
                break
            }
            last = word.kind
            return true
        }
    }

    public static func convertSpokenNumbers(_ text: String) -> String {
        let tokens = text.split(separator: " ").map(NumToken.init)
        var out: [String] = []
        var i = 0
        while i < tokens.count {
            if let (digits, next) = readDigitRun(at: i, in: tokens) {
                out.append(digits)
                i = next
                continue
            }
            let (digits, next) = readSingleNumber(at: i, in: tokens)
            if let digits {
                out.append(digits)
            } else {
                out.append(contentsOf: tokens[i..<next].map(\.text))
            }
            i = next
        }
        return out.joined(separator: " ")
    }

    private static func readDigitRun(at start: Int, in tokens: [NumToken]) -> (String, Int)? {
        func open(_ j: Int) -> Bool { j < tokens.count && (j == start || (tokens[j - 1].trailing.isEmpty && tokens[j].leading.isEmpty)) }
        var pieces: [(value: Int, start: Int)] = []
        var j = start
        while open(j) {
            var reading = NumReading()
            var end = j
            while open(end), let words = tokens[end].words {
                var next = reading
                guard words.allSatisfy({ next.read($0) }) else { break }
                reading = next
                end += 1
            }
            guard reading.last != nil, pieces.isEmpty || reading.value < 100 else { break }
            pieces.append((reading.value, j))
            j = end
        }
        if open(j),
           ordinals.contains(tokens[j].key) || tokens[j].key == "point" || numberSuffixes.contains(where: { $0.0[0] == tokens[j].key }),
           let last = pieces.popLast() {
            j = last.start
        }
        guard pieces.count > 1 else { return nil }
        let anchored = start > 0 && tokens[start - 1].trailing.isEmpty && numberAnchors.contains(tokens[start - 1].key)
        let values = pieces.map(\.value)
        let shouldJoin = anchored || values.count > 2 || (values.count == 2 && (13...29).contains(values[0]) && values[1] >= 10)
        guard shouldJoin else {
            return (tokens[start..<j].map(\.text).joined(separator: " "), j)
        }
        return (tokens[start].leading + values.map(String.init).joined() + tokens[j - 1].trailing, j)
    }

    private static func readSingleNumber(at start: Int, in tokens: [NumToken]) -> (String?, Int) {
        func open(_ j: Int) -> Bool { j < tokens.count && (j == start || (tokens[j - 1].trailing.isEmpty && tokens[j].leading.isEmpty)) }
        func single(_ j: Int, _ kind: NumKind) -> NumWord? {
            guard open(j), let w = tokens[j].words, w.count == 1, w[0].kind == kind else { return nil }
            return w[0]
        }
        func lookup(_ j: Int) -> [NumWord]? {
            if tokens[j].key == "and" { return [(0, .andWord)] }
            if j == start, tokens[j].key == "a", (single(j + 1, .hundred) ?? single(j + 1, .scale)) != nil { return [(1, .unit)] }
            return tokens[j].words
        }
        func suffix(at j: Int) -> (String, Int)? {
            for (words, sym) in numberSuffixes {
                if words.indices.allSatisfy({ open(j + $0) && tokens[j + $0].key == words[$0] }) {
                    return (sym, j + words.count)
                }
            }
            return nil
        }

        let first = tokens[start]
        if let rawInt = Int(first.core), (1...999).contains(rawInt),
           open(start + 1), indianScales.contains(tokens[start + 1].key),
           let scaleWord = single(start + 1, .scale) {
            let expanded = rawInt * scaleWord.value
            let unit = suffix(at: start + 2)
            let endIdx = unit?.1 ?? (start + 2)
            let formatted = expanded.formatted(.number.locale(Locale(identifier: "en_IN")))
            return (first.leading + formatted + (unit?.0 ?? "") + tokens[endIdx - 1].trailing, endIdx)
        }
        if first.core.wholeMatch(of: /\d+(?:[.,]\d+)*/) != nil, let (sym, end) = suffix(at: start + 1) {
            return (first.leading + first.core + sym + tokens[end - 1].trailing, end)
        }

        var reading = NumReading()
        var end = start
        var beforeAnd: (NumReading, Int)?
        var afterScale: (NumReading, Int)?
        while open(end), let spoken = lookup(end) {
            var next = reading
            guard spoken.allSatisfy({ next.read($0) }) else { break }
            if next.last == .andWord { beforeAnd = (reading, end) }
            if next.last == .scale { afterScale = (next, end + 1) }
            reading = next
            end += 1
        }
        guard end > start else { return (nil, start + 1) }
        if let beforeAnd, reading.last == .andWord || (open(end) && tokens[end].words != nil) {
            (reading, end) = beforeAnd
        } else if single(end, .scale) != nil, reading.group > 0, let afterScale {
            (reading, end) = afterScale
        }

        var fraction = ""
        var namedScale: String?
        while open(end), tokens[end].key == "point" {
            var digits = ""
            var j = end + 1
            while let d = single(j, .unit) {
                digits += String(d.value)
                j += 1
            }
            guard !digits.isEmpty else { break }
            fraction += "." + digits
            end = j
        }
        if !fraction.isEmpty, single(end, .scale) != nil {
            namedScale = tokens[end].core
            end += 1
        }
        if open(end), ordinals.contains(tokens[end].key) { return (nil, end) }

        let unit = suffix(at: end)
        let anchored = start > 0 && tokens[start - 1].trailing.isEmpty && numberAnchors.contains(tokens[start - 1].key)
        let isCompoundWord = first.core.contains("-")
        // Keep bare small single prose words ("one", "two", "fifty") unless compound ("thirty-five"), multi-word ("twenty thousand"), anchored ("PR 1"), decimal, or suffixed ("50%")
        let isSingleBareWord = (end - start == 1) && !isCompoundWord && fraction.isEmpty && unit == nil && !anchored
        if isSingleBareWord {
            return (nil, end)
        }
        if unit == nil, first.key == "a", end - start <= 2 {
            return (nil, end)
        }

        var value = reading.value
        if fraction.isEmpty, reading.last == .scale, reading.scales == 1, reading.scale >= 100_000, value / reading.scale < 1_000 {
            value /= reading.scale
            namedScale = tokens[end - 1].core
        }
        let lastIdx = unit?.1 ?? end
        let isIndian = tokens[start..<end].contains { indianScales.contains($0.key) }
        let formatted: String = if anchored || value < 10_000 {
            String(value)
        } else {
            value.formatted(.number.locale(Locale(identifier: isIndian ? "en_IN" : "en_US")))
        }
        let out = first.leading + formatted + fraction + (namedScale.map { " " + $0 } ?? "") + (unit?.0 ?? "") + tokens[lastIdx - 1].trailing
        return (out, lastIdx)
    }

    // MARK: - 3. Spoken Domains, Emails, Handles, Punctuation, & Scratch That

    public static func applySpokenCommandsAndSymbols(_ text: String, convertNumbers: Bool = true) -> String {
        let withNumbers = convertNumbers ? convertSpokenNumbers(text) : text
        let tokens = joinSpokenDomains(withNumbers.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init))
        let spokenOnly = tokens.map(normKey).filter { !$0.isEmpty }
        if let whole = spokenSymbols.first(where: { $0.words == spokenOnly }) { return whole.symbol }
        if let whole = requestedPunctuation.first(where: { $0.0 == spokenOnly }) { return whole.1.trimmingCharacters(in: .whitespaces) }

        var out = ""
        var capitalizeNext = false
        var i = 0

        func key(_ j: Int) -> String {
            j >= 0 && j < tokens.count ? normKey(tokens[j]) : ""
        }
        func isSingleLetter(_ j: Int) -> Bool {
            key(j).count == 1 && tokens[j].first?.isLetter == true
        }
        func endsSetOff(_ j: Int) -> Bool {
            j < 0 || tokens[j].last.map { ",.!?;:…".contains($0) } == true || apologies.contains(key(j))
        }
        func matches(_ words: [String], at j: Int) -> Bool {
            words.indices.allSatisfy { key(j + $0) == words[$0] }
        }
        func trimTrailing(_ chars: String) {
            while let last = out.last, last == " " || chars.contains(last) { out.removeLast() }
        }
        func dropTrailingApology() {
            trimTrailing(",;:")
            let parts = out.split(separator: " ", omittingEmptySubsequences: false)
            guard let last = parts.last, apologies.contains(last.lowercased().trimmingCharacters(in: edgePunctuation)) else { return }
            out.removeLast(last.count)
        }
        func appendWord(_ word: String) {
            var w = word
            if capitalizeNext, let first = w.first, first.isLowercase {
                w = first.uppercased() + w.dropFirst()
            }
            capitalizeNext = false
            if !out.isEmpty, !out.hasSuffix("\n") { out += " " }
            out += w
        }
        func matchPunctuation(at j: Int) -> (String, Int)? {
            let requested = requestVerbs.contains(key(j - 1)) || (nounMarkers.contains(key(j - 1)) && requestVerbs.contains(key(j - 2)))
            if !requested, nounMarkers.contains(key(j - 1)) { return nil }
            if let (words, sym) = alwaysPunctuation.first(where: { matches($0.0, at: j) }) {
                return (sym, words.count)
            }
            let isLast = tokens[(j + 1)...].allSatisfy { $0.trimmingCharacters(in: edgePunctuation).isEmpty }
            if let (words, sym) = requestedPunctuation.first(where: { matches($0.0, at: j) }),
               requested || (isLast && words == ["period"]) {
                return (sym, words.count)
            }
            return nil
        }

        let sentenceEnds: Set<Character> = [".", "!", "?", "\n"]

        while i < tokens.count {
            let k = key(i)

            if requestVerbs.contains(k) {
                let target = nounMarkers.contains(key(i + 1)) ? i + 2 : i + 1
                if target < tokens.count, matchPunctuation(at: target) != nil {
                    i = target
                    continue
                }
            }

            if let (sym, len) = matchPunctuation(at: i) {
                trimTrailing(",;:" + (sym == "," ? "" : ".!?"))
                out += sym
                capitalizeNext = ".!?".contains(sym)
                i += len
                continue
            }

            if ["new", "next"].contains(k), ["line", "paragraph"].contains(key(i + 1)), !nounMarkers.contains(key(i - 1)) {
                trimTrailing("")
                out += key(i + 1) == "line" ? "\n" : "\n\n"
                capitalizeNext = true
                i += 2
                continue
            }

            let forcedScratch = ["scratch", "strike"].contains(k) && key(i + 1) == "that"
            let setOffScratch = ["remove", "delete", "undo", "cancel"].contains(k) && key(i + 1) == "that"
                && endsSetOff(i - 1) && (i + 2 == tokens.count || endsSetOff(i + 1))
            if forcedScratch || setOffScratch {
                dropTrailingApology()
                trimTrailing(",;:.!?…")
                if let end = out.lastIndex(where: sentenceEnds.contains) {
                    out = String(out[...end])
                } else {
                    out = ""
                }
                capitalizeNext = true
                i += 2
                continue
            }

            if k == "at", i > 0, i + 1 < tokens.count, isDomain(key(i + 1)) {
                let prevKey = key(i - 1)
                let nonEmailLeads: Set<String> = [
                    "look", "see", "available", "hosted", "live", "more", "visit", "check",
                    "shop", "read", "watch", "listen", "apply", "register", "join",
                    "us", "me", "them", "him", "her", "it", "page", "site", "website", "repo", "code", "docs"
                ]
                if !prevKey.isEmpty,
                   !functionWords.contains(prevKey),
                   !nonEmailLeads.contains(prevKey),
                   tokens[i - 1].last.map({ !",.!;?:".contains($0) }) == true,
                   out.last.map({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-" }) == true {
                    // Lowercase the email local-part + domain
                    if let spaceIdx = out.lastIndex(of: " ") {
                        let localPart = out[out.index(after: spaceIdx)...].lowercased()
                        out = String(out[...spaceIdx]) + localPart + "@" + tokens[i + 1].lowercased()
                    } else {
                        out = out.lowercased() + "@" + tokens[i + 1].lowercased()
                    }
                    i += 2
                    continue
                }
            }

            if let (words, sym, attach) = spokenSymbols.first(where: { matches($0.words, at: i) }) {
                let nameIdx = i + words.count
                if sym == "@", isDomain(key(nameIdx)) {
                    if out.last.map({ $0.isLetter || $0.isNumber }) == true {
                        out += "@" + tokens[nameIdx]
                    } else {
                        appendWord("@" + tokens[nameIdx])
                    }
                    i = nameIdx + 1
                    continue
                }
                let attachHandle = attach == .handle && !key(nameIdx).isEmpty && !functionWords.contains(key(nameIdx))
                let attachNum = attach == .number && !key(nameIdx).isEmpty && key(nameIdx).allSatisfy(\.isNumber)
                if attachHandle || attachNum {
                    var end = nameIdx + 1
                    while tokens[end - 1].count == 1, isSingleLetter(end - 1), isSingleLetter(end) { end += 1 }
                    capitalizeNext = false
                    appendWord(sym + tokens[nameIdx..<end].joined())
                    i = end
                    continue
                }
            }

            appendWord(tokens[i])
            i += 1
        }

        return out
            .replacing(#/[ \t]+([,.!?;:])/#, with: { $0.output.1 })
            .replacing(#/([,;:])[,;:]+/#, with: { $0.output.1 })
            .replacing(#/[ \t]*\n[ \t]*/#, with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normKey(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: edgePunctuation)
    }

    private static func isDomain(_ key: String) -> Bool {
        let labels = key.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count > 1
            && labels.last.map { topLevelDomains.union(wordLikeDomains).contains(String($0)) } == true
            && labels.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }
    }

    private static func joinSpokenDomains(_ words: [String]) -> [String] {
        var joined: [String] = []
        var i = 0
        while i < words.count {
            var word = words[i]
            var next = i + 1 < words.count ? words[i + 1] : ""
            if word.dropLast().last.map({ $0.isLetter || $0.isNumber }) == true, word.last == ".",
               next.first?.isLowercase == true, topLevelDomains.contains(normKey(next)) {
                word += next
                i += 1
                next = i + 1 < words.count ? words[i + 1] : ""
            }
            let endsClause = i + 2 == words.count || next.last.map { !$0.isLetter && !$0.isNumber } == true
            if word.lowercased() == "dot", let host = joined.last,
               host.last.map({ $0.isLetter || $0.isNumber }) == true, !["the", "a", "an"].contains(normKey(host)),
               topLevelDomains.contains(normKey(next)) || (wordLikeDomains.contains(normKey(next)) && endsClause) {
                joined[joined.count - 1] += "." + words[i + 1]
                i += 2
                continue
            }
            let remainder = String(word.dropFirst(4))
            if joined.suffix(2).map(normKey) == ["at", "the"], word.lowercased().hasPrefix("rate"), isDomain(normKey(remainder)) {
                joined.append(contentsOf: [String(word.prefix(4)), remainder])
            } else {
                joined.append(word)
            }
            i += 1
        }
        return joined
    }
}
