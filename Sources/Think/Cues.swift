import SwiftUI

/// One thing worth saying in this answer.
struct Cue: Identifiable, Equatable {
    var id: String { text }
    let text: String
    let line: Int  // the sentence it comes from
    var covered = false
    /// The words in `text` that carry it. They are bold, and he has to say each of them in some way.
    var keys: [String] = []
}

// MARK: - From the answer to cues

/// "12 steps" alone means nothing at a glance; "mapped 12 steps in hiring" does. Only words of the answer, in their own order.
enum CueCutter {
    /// What fits on one row of the panel.
    static let room = 42
    private struct Word {
        let text: String, plain: String, line: Int, sentence: Int
        var isNegative: Bool { plain.hasSuffix("n't") || ["not", "never", "no", "without", "can't"].contains(plain) }
        var isName: Bool { text.first!.isUppercase && plain != "i" && !plain.hasPrefix("i'") }
        /// Joins the words that mean something: a cue neither ends with one nor is torn off before it.
        var isSmall: Bool { language.stop.contains(plain) || isJoin }
        var isJoin: Bool { language.joins.contains(plain) || language.turns.contains(plain) }
        var endsClause: Bool { text.last.map { ",;:.?!".contains($0) } ?? false }
    }
    private struct Span { var from: Int, to: Int, keys: [ClosedRange<Int>] }

    static func cues(_ lines: [String], _ keys: [String]) -> [Cue] {
        let words = read(lines)
        var taken = keys.compactMap { find($0, in: words) }.sorted { $0.lowerBound < $1.lowerBound }
        // An answer without marked phrases: the start of each sentence.
        if taken.isEmpty {
            taken = words.indices.filter { $0 == 0 || words[$0 - 1].sentence != words[$0].sentence }.map { $0...$0 }
        }
        var spans: [Span] = []
        for key in taken where spans.last.map({ $0.to < key.lowerBound }) ?? true {
            if let last = spans.last, last.keys.count == 1, words[last.from].sentence == words[key.lowerBound].sentence,
                length(words[last.from...key.upperBound]) <= room
            {
                spans[spans.count - 1].to = key.upperBound
                spans[spans.count - 1].keys.append(key)
            } else {
                spans.append(Span(from: key.lowerBound, to: key.upperBound, keys: [key]))
            }
        }
        var cues: [Cue] = []
        for (i, span) in spans.enumerated() {
            let part = grow(
                span, words, after: i > 0 ? spans[i - 1].to : -1, before: i + 1 < spans.count ? spans[i + 1].from : words.count)
            let text = clean(words[part])
            if cues.contains(where: { $0.text == text }) { continue }  // the text is its name
            cues.append(Cue(text: text, line: words[span.from].line, keys: span.keys.map { clean(words[$0.clamped(to: part)]) }))
        }
        return cues
    }

    private static func read(_ lines: [String]) -> [Word] {
        var words: [Word] = []
        var sentence = 0
        for (i, line) in lines.enumerated() {
            for part in line.split(separator: " ") {
                words.append(Word(text: String(part), plain: Follower.split(String(part)).joined(separator: " "), line: i, sentence: sentence))
            }
            if let end = line.last, !",;:".contains(end), !end.isLetter { sentence += 1 }  // a long sentence is cut into lines, mostly at a comma
        }
        return words
    }

    /// The first place of a phrase. Its first and last word may be parts of a word: "payment" in "payments".
    private static func find(_ key: String, in words: [Word]) -> ClosedRange<Int>? {
        let key = key.split(separator: " ").map { Follower.split(String($0)).joined(separator: " ") }.filter { !$0.isEmpty }
        guard !key.isEmpty, key.count <= words.count else { return nil }
        return (0...(words.count - key.count)).first { start in
            key.indices.allSatisfy { i in
                let word = words[start + i].plain
                return word == key[i] || i == key.count - 1 && word.hasPrefix(key[i]) || i == 0 && word.hasSuffix(key[i])
            }
        }.map { $0...($0 + key.count - 1) }
    }

    /// The best piece of the sentence around the phrase: starts and ends where one would breathe.
    private static func grow(_ span: Span, _ words: [Word], after: Int, before: Int) -> ClosedRange<Int> {
        let sentence = words[span.from].sentence
        var from = span.from
        var to = span.to
        while to > from, length(words[from...to]) > room + 8 { to -= 1 }  // a very long phrase: its beginning
        while from > after + 1, words[from - 1].sentence == sentence, length(words[from - 1...span.from]) <= room { from -= 1 }
        var end = to
        while end + 1 < before, words[end + 1].sentence == sentence, length(words[span.from...end + 1]) <= room { end += 1 }
        var best = (cost: Double.infinity, part: span.from...to)
        for a in from...span.from {
            for b in to...end where length(words[a...b]) <= room || a == span.from && b == to {
                let cost = cost(a...b, words, key: span.from...to)
                if cost < best.cost { best = (cost, a...b) }
            }
        }
        return best.part
    }

    private static func cost(_ part: ClosedRange<Int>, _ words: [Word], key: ClosedRange<Int>) -> Double {
        let (a, b) = (part.lowerBound, part.upperBound)
        let first = words[a]
        let last = words[b]
        var cost = 0.3 * abs(Double(part.count) - 6)
        let startsSentence = a == 0 || words[a - 1].sentence != first.sentence
        if startsSentence { cost -= 0.5 }
        if !startsSentence, !words[a - 1].endsClause {
            cost += first.isSmall && !first.isJoin ? 0.3 : words[a - 1].isJoin ? 0.5 : 2.5
        }
        // "haven't been through the signup" must not become "been through the signup".
        if a > 0, words[max(0, a - 4)..<a].contains(where: { $0.sentence == first.sentence && $0.isNegative }) { cost += 6 }
        // "ask | them what they get": he would ask himself who "them" is.
        if ["me", "us", "them", "him"].contains(first.plain) { cost += 3 }
        if a < key.lowerBound, first.isJoin { cost += 2 }
        if !last.endsClause, b + 1 < words.count, words[b + 1].sentence == last.sentence {
            cost += words[b + 1].isJoin ? 0.5 : 2.5
        }
        if b > key.upperBound, last.isSmall, !last.endsClause { cost += 5 }
        for i in part
        where i < b && !(key.contains(i) && key.contains(i + 1)) && (words[i].endsClause || language.joins.contains(words[i].plain)) {
            cost += 1
        }
        // Which company it was: "At Acme, I led a team of four".
        if startsSentence, first.isSmall, a < b, words[a + 1].isName { cost -= 4 }
        return cost
    }

    private static func length(_ words: ArraySlice<Word>) -> Int { words.reduce(-1) { $0 + $1.text.count + 1 } }
    private static func clean(_ words: ArraySlice<Word>) -> String {
        words.map(\.text).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!\"'‘’“”"))
    }
}

// MARK: - Has he said it?

/// Compares what was heard with a cue, on the Mac and in a few milliseconds. He says it in his own words, with an accent,
/// and the transcript has holes, so words count by their stem, numbers by their value and a misheard word by its letters.
/// In doubt a cue stays open: he can live with seeing it a little longer, not with skipping it.
struct Ear {
    private struct Token { let word: String, letters: [UInt8] }
    /// For every cue its keys, each as words with a weight. Words that are all over the answer ("first", "users") prove little.
    private var cues: [(id: String, keys: [[(token: Token, weight: Double)]])] = []

    init(_ cues: [Cue] = [], in lines: [String] = []) {
        let spoken = lines.map { Self.tokens($0).map(\.token) }
        func weigh(_ token: Token) -> Double {
            let lines = spoken.filter { line in line.contains { Self.likeness($0, token) == 1 } }
            return 1 / Double(max(1, lines.count))
        }
        self.cues = cues.map { cue in
            // "how many patients" when he talks of patients all the time: then the words around the phrase count too.
            let keys = cue.keys.map { key in
                let words = Self.tokens(key).map { (token: $0.token, weight: weigh($0.token)) }
                if words.map(\.weight).reduce(0, +) >= Self.solid { return words }
                return Self.tokens(cue.text).map { (token: $0.token, weight: weigh($0.token)) }
            }
            return (cue.id, keys.filter { !$0.isEmpty })
        }
    }

    /// The cues he has covered. `from`: the words before this place do not count for a cue he brought back.
    func covered(_ said: String, from: (String) -> Int = { _ in 0 }) -> [String] {
        let words = Self.words(said)
        let heard = Self.tokens(said, joined: true)
        return cues.filter { cue in
            let start = max(from(cue.id), words.count - 60)  // what he said long ago was judged long ago
            let now = heard.drop { $0.place < start }
            return !cue.keys.isEmpty && cue.keys.allSatisfy { Self.score($0, now) >= Self.enough }
        }.map(\.id)
    }

    /// Chosen on the "tune" half of the recorded answers: no false "covered" there from 0.62 up.
    private static let enough = 0.64, solid = 0.9

    /// How much of the phrase was said close together, 0...1. A number that is not there cannot be made up for.
    private static func score(_ key: [(token: Token, weight: Double)], _ heard: ArraySlice<(token: Token, place: Int)>) -> Double {
        let hits = key.map { part in
            heard.compactMap { h in
                let like = likeness(part.token, h.token)
                return like > 0 ? (place: h.place, value: like * part.weight) : nil
            }
        }
        if zip(key, hits).contains(where: { $0.token.letters[0] < 58 && $1.isEmpty }) { return 0 }
        let reach = key.count * 2 + 5
        var best = 0.0
        for start in Set(hits.joined().map(\.place)).sorted() {
            let near = hits.map { places in
                places.filter { $0.place >= start && $0.place < start + reach }.map(\.value).max() ?? 0
            }
            let sum = near.reduce(0, +)
            best = max(best, sum)
        }
        return best / key.map(\.weight).reduce(0, +)
    }

    // MARK: Words

    private static let dull = Set(
        """
        a an the this that these those it its i me my mine we us our you your he she they them their his her who which what how when where why \
        is are was were be been being am do does did have has had will would could can should might must to of in on at for from with by as and \
        or but so if than then into about over under between out up down not no yes just more most very really some any all each every \
        there here also only same own get gets got make made one thing things something i'd i've i'm i'll we'd we've it's that's what's he's \
        they've let go went um uh okay like
        """.split(separator: " ").map(String.init))
    private static let irregular = [
        "led": "lead", "built": "build", "paid": "pay", "kept": "keep", "sent": "send", "lost": "lose", "took": "take",
        "taken": "take",
        "came": "come", "ran": "run", "won": "win", "wrote": "write", "written": "write", "spent": "spend", "people": "person",
        "persons": "person", "1st": "first", "2nd": "second", "3rd": "third", "chose": "choose", "sold": "sell", "held": "hold",
    ]
    private static let endings = Set(
        (" s es ed d e ing er ers or ors al als ion ions ation ations ication ied ies y ly ity ment ments ive ration ering ered"
            + " sion de ded ding ance iance ting ted ning").components(separatedBy: " "))
    private static let small = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
        "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80,
        "ninety": 90,
    ]

    /// "12,500" is one word.
    private static func words(_ text: String) -> [String] {
        Follower.split(text.replacingOccurrences(of: #"(\d),(\d{3})"#, with: "$1$2", options: .regularExpression))
    }

    /// The words that mean something, with their place in the text. "twenty six" and "26" are one word. `joined` adds neighbours
    /// written as one, because the recognizer hears "data base" and "web site".
    private static func tokens(_ text: String, joined: Bool = false) -> [(token: Token, place: Int)] {
        let words = words(text)
        var out: [(token: Token, place: Int)] = []
        func add(_ word: String, _ place: Int) { out.append((Token(word: word, letters: Array(word.utf8)), place)) }
        var i = 0
        while i < words.count {
            let start = i
            var number = 0
            var isNumber = false
            var open = true  // open: "twenty" and "hundred" may go on, "26" may not
            while i < words.count, number < 1_000_000_000_000 {  // "thousand thousand thousand …" must not run over
                if words[i] == "hundred" || words[i] == "thousand" {
                    number = max(1, number) * (words[i] == "hundred" ? 100 : 1000)
                    open = words[i] == "hundred"
                } else if open, let n = small[words[i]], !isNumber || n < 10 && number % 10 == 0 || number % 100 == 0 {
                    number += n
                    open = number % 10 == 0 && n >= 20
                } else if !isNumber, let n = Int(words[i]) {
                    number = n
                    open = false
                } else {
                    break
                }
                isNumber = true
                i += 1
            }
            if isNumber {
                if number != 1 { add(String(number), start) }
                continue
            }
            let word = irregular[words[i]] ?? words[i]
            if !dull.contains(word) { add(word, i) }
            if joined, i + 1 < words.count, words[i].count > 1, words[i + 1].count > 2 { add(words[i] + words[i + 1], i) }
            i += 1
        }
        return out
    }

    /// 1: the same word in some form. Less: probably the same word, misheard. 0: another word.
    private static func likeness(_ a: Token, _ b: Token) -> Double {
        if a.word == b.word { return 1 }
        guard let first = a.letters.first, first == b.letters.first, first > 57 else { return 0 }  // numbers are right or wrong
        let shared = zip(a.letters, b.letters).prefix { $0 == $1 }.count
        if shared >= 3, [a, b].allSatisfy({ endings.contains(String(decoding: $0.letters.dropFirst(shared), as: UTF8.self)) }) {
            return 1
        }
        let (n, m) = (a.letters.count, b.letters.count)
        guard min(n, m) >= 5, abs(n - m) <= 2 else { return 0 }
        var row = Array(0...m)
        for i in 1...n {
            var corner = row[0]
            row[0] = i
            for j in 1...m {
                let next = min(row[j] + 1, row[j - 1] + 1, corner + (a.letters[i - 1] == b.letters[j - 1] ? 0 : 1))
                corner = row[j]
                row[j] = next
            }
        }
        let like = 1 - Double(row[m]) / Double(max(n, m))
        return like >= 0.75 ? like : 0
    }
}

// MARK: - The cues of the card on screen

extension Model {
    /// After every change of the card. What he has covered is kept in the card, so it is still there after an interruption or a step back.
    func updateCues(from old: Card?) {
        guard var card, !card.isBridge else {
            if !cues.isEmpty { cues = [] }
            return
        }
        if old?.id != card.id || old?.ai != card.ai || old?.entry?.id != card.entry?.id || old?.thinking != card.thinking {
            // Still being written: only the sentences that are finished, so no cue changes under his eyes.
            if card.thinking, let ai = card.ai {
                card.ai = ai.range(of: #"^[\s\S]*[.?!](?=\**\s)"#, options: .regularExpression).map { String(ai[$0]) } ?? ""
            }
            let lines = sentences(card.body)
            let new = CueCutter.cues(lines, card.keys)
            ear = Ear(new, in: lines)
            // He told it all and came back to it: from the beginning.
            if old?.id != card.id, new.allSatisfy({ card.covered.contains($0.text) }), !card.covered.isEmpty {
                cues = new
                self.card?.covered = []
                return
            }
            show(new, covered: card.covered)
        } else if old?.covered != card.covered {
            show(cues, covered: card.covered)
        }
    }

    private func show(_ new: [Cue], covered: [String]) {
        let marked = new.map { Cue(text: $0.text, line: $0.line, covered: covered.contains($0.text), keys: $0.keys) }
        if cues != marked { cues = marked }
    }

    /// At most five, in the order of the answer: what he said last and what is still to say. Covered ones stay as long as there is room.
    var cuesOnScreen: [Cue] {
        let open = cues.filter { !$0.covered }
        let said = (card?.covered ?? []).filter { text in cues.contains { $0.text == text } }
        let last = said.suffix(max(Self.cueRows - open.count, 1))
        let next = open.prefix(Self.cueRows - last.count).map(\.text)
        return cues.filter { last.contains($0.text) || next.contains($0.text) }
    }
    static let cueRows = 5

    /// His words so far, sentence by sentence and as they come.
    func hearCues(_ said: String) {
        guard let card, cues.contains(where: { !$0.covered }) else { return }
        for text in ear.covered(said, from: { card.reopened[$0] ?? 0 }) where !card.covered.contains(text) { cover(text) }
    }

    private func cover(_ text: String) {
        guard var new = card else { return }
        new.covered.append(text)
        new.coveredAt = Date()
        card = new
        if tip == text { tip = "" }
        if new.reopened[text] == nil { happened(.covered, text) }
    }

    /// A click: said, or still to say. One that was brought back needs new words to be covered again.
    func mark(_ cue: Cue) {
        guard cue.covered else {
            cover(cue.text)
            return
        }
        card?.reopened[cue.text] = follower.total
        card?.covered.removeAll { $0 == cue.text }
    }
}

/// The answer as a few cues that go quiet when he has covered them, in any order and in his own words.
struct CueView: View {
    let m: Model
    let scale: Double

    /// The AI's answer comes sentence by sentence: the room for five is there from the start.
    private var rows: Int {
        m.card?.isBridge == true ? 3 : m.card?.ai != nil ? Model.cueRows : min(Model.cueRows, max(1, m.cues.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.cues.isEmpty, let text = m.card?.body {
                Text(text).font(.system(size: 12.5 * scale)).foregroundStyle(Ink.now)  // a hint, or the first words of an answer
            }
            ForEach(m.cuesOnScreen) { cue in
                HStack(spacing: 8 * scale) {
                    Image(systemName: cue.covered ? "checkmark" : "circle.fill")
                        .font(.system(size: (cue.covered ? 11 : 5) * scale, weight: .bold)).foregroundStyle(
                            cue.covered ? Ink.dim : Ink.mint
                        )
                        .frame(width: 14 * scale)
                    styled(cue).minimumScaleFactor(0.8)
                }
                .row(height: Self.row * scale).onTap { m.mark(cue) }
                .accessibilityLabel(cue.text).accessibilityValue(cue.covered ? tr("Said") : tr("Not said"))
            }
        }
        .frame(
            maxWidth: .infinity, minHeight: Double(rows) * Self.row * scale, maxHeight: Double(rows) * Self.row * scale,
            alignment: .topLeading
        )
        .animation(.easeOut(duration: 0.3), value: m.cuesOnScreen)
    }
    static let row = 26.0
    /// Room for five, whatever the answer has.
    static let height = Double(Model.cueRows) * row

    /// One weight for all states of a row, so nothing moves when it goes quiet.
    private func styled(_ cue: Cue) -> Text {
        var text = AttributedString(cue.text)
        text.font = .system(size: 12.5 * scale)
        text.foregroundColor = cue.covered ? Ink.dim : Ink.now
        for key in cue.keys {
            guard let range = text.range(of: key) else { continue }
            text[range].font = .system(size: 12.5 * scale, weight: .semibold)
            text[range].foregroundColor = cue.covered ? Ink.dim : Ink.strong
        }
        return Text(text)
    }
}
