import Foundation

enum TextFilter {
    /// Typical Whisper "hallucinations" on silence (they stem from subtitle training data).
    private static let hallucinations = [
        "untertitel im auftrag des zdf",
        "untertitelung im auftrag des zdf",
        "untertitel der amara.org-community",
        "amara.org",
        "thank you for watching",
        "thanks for watching",
    ]

    /// Subtitle credits Whisper invents on silence ("Untertitel von <name>"): only a short text that
    /// starts with this counts, so a real sentence containing the words is kept.
    private static let hallucinationPrefixes = ["untertitel von "]
    private static let maxPrefixHallucinationLength = 45

    /// Cleans the raw Whisper result. Empty string = discard.
    static func clean(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = t.lowercased()
        for h in hallucinations where low.contains(h) && t.count < h.count + 30 {
            return ""
        }
        for p in hallucinationPrefixes where low.hasPrefix(p) && t.count <= maxPrefixHallucinationLength {
            return ""
        }
        let core = low.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        return core.isEmpty ? "" : t
    }

    /// Guard against the language model "answering", adding or omitting something instead of cleaning up.
    /// If the result is not plausible, Utter pastes the raw text (what Whisper recognized).
    /// - All modes: non-empty, at most `maxLength` characters
    ///   (Normal 1.2×raw+20, Translate 3×raw+80, Prompt 4×raw+600).
    /// - Normal only (cleanup must not say anything new and must not omit anything essential), see
    ///   `keepsSpokenWords`. `vocabulary`: dictionary terms (they do not count as "new").
    static func plausible(cleaned: String, raw: String, mode: DictationMode = .normal,
                          vocabulary: [String] = []) -> Bool {
        let c = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty, c.count <= maxLength(raw: raw.count, mode: mode) else { return false }
        guard mode == .normal else { return true }
        return keepsSpokenWords(cleaned: c, raw: raw, vocabulary: vocabulary)
    }

    static func maxLength(raw: Int, mode: DictationMode) -> Int {
        switch mode {
        case .normal: return raw * 6 / 5 + 20
        case .translate: return raw * 3 + 80
        case .prompt: return raw * 4 + 600
        }
    }

    /// Longest allowed run of new words (more = an appended sentence, e.g. an answer).
    static let maxNewWordRun = 2
    /// Highest share of new words (at least 1 new word is always allowed).
    static let maxNewWordShare = 0.2
    /// Minimum share of the spoken words that must appear in the result (otherwise content is missing).
    static let minKeptShare = 0.6

    /// Rules (words case-insensitive; hyphen/apostrophe join, e.g. "E-Mail" = "email";
    /// two consecutive spoken words also count when written together, "e mail" = "email"):
    /// 1. At most `maxNewWordShare` new words, never more than `maxNewWordRun` new ones in a row.
    /// 2. Numbers in digits: known if spoken/recognized that way; otherwise at most as many new
    ///    digit numbers as spoken number words ("three" → "3"; "at 8" → "at 9" is rejected).
    /// 3. At least `minKeptShare` of the spoken words (excluding fillers/spoken commands) are kept
    ///    (the rule is skipped for fewer than 3 such words; dictionary hits count for up to 2).
    static func keepsSpokenWords(cleaned: String, raw: String, vocabulary: [String] = []) -> Bool {
        let rawWords = words(raw)
        var known = Set(rawWords)
        for (a, b) in zip(rawWords, rawWords.dropFirst()) { known.insert(a + b) }
        for term in vocabulary { for w in words(term) { known.insert(w) }; known.insert(words(term).joined()) }
        let rawDigits = Set(rawWords.filter(isDigits))
        let spokenNumbers = rawWords.filter(isNumberWord).count

        let out = words(cleaned)
        guard !out.isEmpty else { return false }
        var newWords = 0, run = 0, newNumbers = 0
        for w in out {
            if isDigits(w) {
                run = 0
                if !rawDigits.contains(w) { newNumbers += 1 }
                continue
            }
            if known.contains(w) {
                run = 0
            } else {
                newWords += 1
                run += 1
                if run > maxNewWordRun { return false }
            }
        }
        guard newNumbers <= spokenNumbers else { return false }
        guard newWords <= max(1, Int(Double(out.count) * maxNewWordShare)) else { return false }

        // Content preserved: spoken words (unique, excluding fillers/spoken commands/number words).
        let outSet = Set(out)
        var outJoined = outSet
        for (a, b) in zip(out, out.dropFirst()) { outJoined.insert(a + b) }
        let spoken = Set(rawWords).filter { !fillerOrCommand.contains($0) && !isNumberWord($0) && !isDigits($0) }
        guard spoken.count >= 3 else { return true }
        var kept = spoken.filter { w in
            outJoined.contains(w) || (w.count >= 3 && outSet.contains { $0.count > w.count && $0.hasPrefix(w) })
        }.count
        // A dictionary term often replaces up to two misrecognized words ("super base" → "Supabase").
        let vocabTerms = Set(vocabulary.map { words($0).joined() })
        let rawSet = Set(rawWords)
        let vocabHits = out.filter { vocabTerms.contains($0) && !rawSet.contains($0) }.count
        kept = min(spoken.count, kept + 2 * vocabHits)
        return Double(kept) >= Double(spoken.count) * minKeptShare
    }

    /// Words in lowercase. Hyphen and apostrophe join ("e-mail" → "email", "don't" → "dont"),
    /// everything other than letters/digits separates.
    static func words(_ s: String) -> [String] {
        let joined = s.lowercased().filter { !"-'’‐–".contains($0) }
        return joined.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    private static func isDigits(_ w: String) -> Bool {
        !w.isEmpty && w.allSatisfy { $0.isNumber }
    }

    /// Number and ordinal words (de/en) that cleanup may write as digits.
    static func isNumberWord(_ w: String) -> Bool {
        if numberWords.contains(w) { return true }
        let suffixes = ["zig", "ßig", "zehn", "hundert", "tausend", "teen", "teenth", "tieth"]
        return w.count > 4 && suffixes.contains { w.hasSuffix($0) }
    }

    private static let numberWords: Set<String> = [
        "null", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn",
        "elf", "zwölf", "hundert", "tausend", "million", "millionen", "milliarde", "milliarden", "halb",
        "erste", "erster", "erstes", "ersten", "erstens", "zweite", "zweiten", "zweitens", "dritte", "dritten",
        "drittens", "vierte", "vierten", "viertens", "fünfte", "fünften", "fünftens",
        "zero", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        "hundred", "thousand", "billion", "half", "first", "second", "third", "fourth", "fifth",
    ]

    /// Fillers and spoken punctuation/commands – may disappear during cleanup.
    private static let fillerOrCommand: Set<String> = [
        "ähm", "äh", "öh", "ähh", "hm", "hmm", "mhm", "uh", "um", "uhm", "er", "erm",
        "punkt", "komma", "fragezeichen", "ausrufezeichen", "doppelpunkt", "semikolon", "neue", "neuer",
        "zeile", "absatz", "nein", "also", "quasi", "halt", "sozusagen",
        "period", "comma", "question", "exclamation", "colon", "semicolon", "mark", "new", "line",
        "paragraph", "no", "like", "basically",
    ]

    static func stripWrapper(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<transkript>", with: "")
            .replacingOccurrences(of: "</transkript>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs: [(Character, Character)] = [("\"", "\""), ("„", "“"), ("“", "”")]
        for (open, close) in pairs where t.count >= 2 && t.first == open && t.last == close {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }
}
