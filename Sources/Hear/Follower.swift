import Foundation

/// Finds where in the answer the speaker is. Forward only; small slips and skipped words are fine.
struct Follower {
    private(set) var words: [(w: String, s: Int)] = [], ptr = -1, spoken = 0
    private var tail: [String] = [], current = 0, skip = 0
    /// Words of the open utterance that he said to the card before.
    private var before = 0
    private var count: Int
    init(_ sentences: [String], after old: Follower? = nil) {
        let open = old?.current ?? 0
        (current, skip, before) = (open, open, open)
        count = sentences.count
        for (i, t) in sentences.enumerated() { words += Self.split(t).map { ($0, i) } }
    }
    /// The answer is still being written: take the new text, keep the place.
    mutating func update(_ sentences: [String]) {
        let f = Follower(sentences)
        words = f.words
        count = f.count
        ptr = min(ptr, words.count - 1)
    }
    static func split(_ s: String) -> [String] {
        s.lower.replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(
            String.init)
    }
    mutating func jump(_ line: Int) {
        ptr = (words.firstIndex { $0.s == line } ?? 0) - 1
        tail = []
        skip = current
    }  // the open utterance keeps coming back whole: its old words must not undo the jump
    /// `live` is the utterance so far; `ended` closes it. Returns the line to highlight.
    mutating func hear(_ live: String, ended: Bool) -> Int {
        let now = Self.split(live)
        current = now.count
        let said = Array((tail + now.dropFirst(skip)).suffix(7))
        if ended {
            tail = said
            spoken += max(0, current - before)
            (current, before) = (0, 0)
            skip = 0
        }
        guard !words.isEmpty, said.count >= 2 else { return line }
        var best = (score: 0.0, p: ptr)
        for p in max(0, ptr - 1)..<min(words.count, max(0, ptr) + 45) {
            var j = p
            var score = 0.0
            var first = true
            for w in said.reversed() {
                if j < 0 { break }
                if let k = stride(from: j, through: max(0, j - 2), by: -1).first(where: { words[$0].w == w }) {
                    score += w.count > 3 ? 1 : 0.5
                    j = k - 1
                } else if first {
                    score -= 0.6
                }
                first = false
            }
            score -= 0.02 * Double(abs(p - ptr - 1))
            if score > best.score { best = (score, p) }
        }
        if best.score >= 2, best.p > ptr { ptr = best.p }
        return line
    }
    var total: Int { spoken + max(0, current - before) }
    /// What he says to this card of the utterance `text`.
    func own(_ text: String) -> String { before == 0 ? text : text.split(separator: " ").dropFirst(before).joined(separator: " ") }
    /// How many words of the line on screen he has already said.
    var place: Int {
        guard ptr >= 0, words[ptr].s == line, let f = words.firstIndex(where: { $0.s == words[ptr].s }) else { return 0 }
        return ptr - f + 1
    }
    var line: Int {
        guard ptr >= 0 else { return 0 }
        let s = words[ptr].s
        return ptr + 1 < words.count && words[ptr + 1].s != s ? min(s + 1, count - 1) : s
    }
    /// He tells it in his own words, by the cues: whether all of them are covered. His place in the text means nothing then.
    var told: Bool?
    /// A few words that sound like the last line are not the end.
    var finished: Bool { told ?? (ptr >= 0 && ptr >= words.count - 3 && total * 2 >= words.count) }
}
