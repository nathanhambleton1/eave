import Foundation

/// How well a name fits what was typed. Higher is better; nil is no match.
enum Fuzzy {
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }

    /// `query` must already be folded and trimmed.
    static func score(_ query: String, _ name: String) -> Double? {
        guard !query.isEmpty else { return nil }
        let folded = fold(name)
        let length = Double(min(folded.count, 60))
        if folded == query { return 1000 }
        if folded.hasPrefix(query) { return 900 - length }

        let words = split(name)
        let terms = query.split(separator: " ").map(String.init)
        if words.contains(where: { $0.hasPrefix(query) }) { return 800 - length }
        if terms.count > 1, terms.allSatisfy({ term in words.contains { $0.hasPrefix(term) } }) { return 780 - length }
        let initials = String(words.compactMap(\.first))
        if query.count > 1, initials.hasPrefix(query) { return 760 - length }
        if query.count > 1, folded.contains(query) { return 600 - length }
        if terms.count > 1, terms.allSatisfy({ folded.contains($0) }) { return 560 - length }
        return query.count > 1 ? scattered(query, folded, words) : nil
    }

    /// "vsc" in "visual studio code": the letters in order, starting a word, and not too spread out.
    private static func scattered(_ query: String, _ name: String, _ words: [String]) -> Double? {
        let letters = Array(query.filter { $0 != " " }), text = Array(name)
        guard let first = letters.first, words.contains(where: { $0.first == first }) else { return nil }
        var best: Double?
        for start in text.indices where text[start] == first && (start == 0 || !text[start - 1].isLetter) {
            var at = start, gaps = 0, matched = 1
            while matched < letters.count {
                guard let next = text[(at + 1)...].firstIndex(of: letters[matched]) else { break }
                gaps += next - at - 1
                at = next
                matched += 1
            }
            if matched == letters.count, gaps <= letters.count * 4 { best = max(best ?? 0, 400 - Double(gaps) * 12) }
        }
        return best.flatMap { $0 > 0 ? $0 : nil }
    }

    /// Words, also split where camelCase starts a new one.
    static func split(_ name: String) -> [String] {
        var words: [String] = [], word = ""
        var previous: Character = " "
        for c in name {
            if !c.isLetter && !c.isNumber {
                if !word.isEmpty { words.append(word); word = "" }
            } else {
                if c.isUppercase, previous.isLowercase, !word.isEmpty { words.append(word); word = "" }
                word.append(c)
            }
            previous = c
        }
        if !word.isEmpty { words.append(word) }
        return words.map(fold)
    }
}
