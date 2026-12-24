import Foundation

/// Finds a prepared question by the words of what was asked, on the Mac and in about a millisecond. A question in other words is no clear
/// match here: then the quick model decides.
final class Matcher {
    private struct Wording {
        let entry: Int
        /// The words that carry its subject, and all of them.
        let tokens: Set<String>, words: Set<String>
    }
    let entries: [Entry]
    private let language: Language
    private var idf: [String: Double] = [:]
    private var wordings: [Wording] = []
    static let strong = 0.655, weak = 0.42

    init(_ entries: [Entry], _ language: Language = Current.now.language) {
        self.entries = entries
        self.language = language
        var seen: [String: Set<Int>] = [:]
        for (i, entry) in entries.enumerated() {
            for text in entry.variants {
                let tokens = tokens(text)
                wordings.append(Wording(entry: i, tokens: tokens, words: Set(Follower.split(text))))
                tokens.forEach { seen[$0, default: []].insert(i) }
            }
        }
        idf = seen.mapValues { log1p(Double(entries.count) / Double($0.count)) }
    }

    private func tokens(_ text: String) -> Set<String> {
        let words = text.lower.replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        return Set(
            words.filter { !language.stop.contains($0) }.map { word in
                // Where the endings change, the first five letters find a word again about as well as a real stemmer.
                if language.inflects { return String(word.prefix { $0 != "'" }.prefix(5)) }
                for ending in ["ing", "ed", "es", "s"] where word.count > ending.count + 3 && word.hasSuffix(ending) {
                    return String(word.dropLast(ending.count))
                }
                return word
            })
    }
    static func isQuestion(_ text: String, _ asking: [String] = Current.now.language.cues) -> Bool {
        if text.contains("?") { return true }
        let text = " " + text.lower + " "
        return asking.contains { text.contains(" " + $0 + " ") }
    }

    /// The entry that is certainly meant, or none.
    func clear(_ text: String) -> Entry? { clear(rank(text), text) }
    func clear(_ ranked: [(Entry, Double)], _ text: String) -> Entry? {
        ranked[0].1 >= Self.strong && ranked[0].1 - ranked[1].1 > 0.04 && !isTwisted(text, ranked[0].0) ? ranked[0].0 : nil
    }
    /// "Which role interests you least?" looks like "Which role interests you most?". Such a word must be in the entry's own questions.
    private func isTwisted(_ text: String, _ entry: Entry) -> Bool {
        func turning(_ text: String) -> Set<String> {
            let said = Set(Follower.split(text))
            guard language.inflects else { return said.intersection(language.twist) }
            return language.twist.filter { twist in said.contains { $0.hasPrefix(twist) } }
        }
        return !turning(text).subtracting(turning(entry.variants.joined(separator: " "))).isEmpty
    }

    /// Best entries for what was said. Each sentence is scored on its own, so small talk before the question does not hide it.
    func rank(_ text: String) -> [(Entry, Double)] {
        var parts: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence { parts.append(sentence.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        if parts.count > 1 { parts.append(text) }
        var best = [Double](repeating: 0, count: entries.count)
        for part in parts {
            let asked = tokens(part), words = Set(Follower.split(part))
            // "Why?" or "What do you do?" alone says nothing about the subject: never a clear match.
            if asked.isEmpty { continue }
            let most = asked.subtracting(language.asking).isEmpty ? Self.weak : 1
            let whole = asked.reduce(0) { $0 + (idf[$1] ?? 1.5) }
            for wording in wordings {
                let shared = asked.intersection(wording.tokens)
                if shared.isEmpty { continue }
                let own = wording.tokens.reduce(0) { $0 + (idf[$1] ?? 0) }
                let weight = shared.reduce(0) { $0 + (idf[$1] ?? 0) }
                var score = min(most, weight / (whole * own).squareRoot())
                // Nearly all that makes this wording what it is has to be there: "Walk me through that" is not "Walk me through your CV".
                // And one word in common, "work" in "How do you work on that?" and "with IT?", is enough only when the rest is the same.
                if weight < 0.72 * own || shared.subtracting(language.asking).count < 2,
                    Double(words.intersection(wording.words).count) < 0.7 * Double(words.union(wording.words).count)
                {
                    score = min(Self.weak, score)
                }
                best[wording.entry] = max(best[wording.entry], score)
            }
        }
        // Two to compare, also when there are no answers yet.
        return zip(entries, best).sorted { $0.1 > $1.1 }.map { ($0.0, $0.1) } + (entries.count < 2 ? [(.empty, 0), (.empty, 0)] : [])
    }
}
