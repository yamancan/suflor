import Foundation

extension Set<String> {
    /// Only small words are different. "Which role interests you" and "... least" are two questions, and so are "... with it" and "... without it".
    func means(_ other: Set<String>) -> Bool {
        symmetricDifference(other).allSatisfy { word in language.stop.contains(word) && !language.twist.contains { word.hasPrefix($0) } }
    }
}

/// Everything the other side has said since he last spoke, however it was cut. Without his microphone only time ends it.
struct Turn {
    var pieces: [String] = [] { didSet { at = Date() } }
    private var at = Date()
    var isOver: Bool { at.ago > 15 }
    /// The words that were looked at last, whether they asked something, and the card they brought.
    var asked = Set<String>(), asks = false, card: UUID?
    func with(_ piece: String) -> String {
        (pieces.joined(separator: " ").split(separator: " ").suffix(60).map(String.init) + [piece]).joined(separator: " ")
    }
}

/// What the other side says, and the answer to it. There is one way: with every piece the whole turn is looked at, and the AI says whether
/// a prepared answer fits, a new one is needed, nothing was asked, more is coming, or what stands there is still right.
extension Model {
    /// A short silence, perhaps the end of a question: about half a second is won.
    func peek(_ text: String) {
        if turn.isOver { turn = Turn() }
        if Matcher.isQuestion(text) { answer(turn.with(text)) }
    }

    func handle(_ raw: String, ended: Date) {
        let text = tidy(raw)
        talk.hear(text, mine: false, ended: true)
        happened(.them, text, at: ended)
        if turn.isOver { turn = Turn() }
        add(text)
    }

    /// The final text of the last piece came after it was handed over.
    func correct(_ raw: String) {
        guard turn.pieces.popLast() != nil else { return }  // he is answering already
        add(tidy(raw))
    }
    private func add(_ text: String) {
        let whole = turn.with(text)
        turn.pieces.append(text)
        answer(whole)
    }

    /// The brief has changed: whoever was being asked knew the old one.
    func askAgain() {
        turn.asked = []
        if turn.card == nil, let last = turn.pieces.popLast() { add(last) }
    }
    /// Nothing to read has come for this turn yet.
    private var isOpen: Bool {
        turn.card == nil || [card, pending].contains { $0?.id == turn.card && $0?.body.isEmpty == true && $0?.thinking == false }
    }

    private func answer(_ question: String) {
        let words = Set(Follower.split(question)), asks = Matcher.isQuestion(question)
        guard turn.asked.isEmpty || !words.means(turn.asked) || asks && !turn.asks else { return }
        (turn.asked, turn.asks) = (words, asks)
        ticket += 1
        let mine = ticket, asked = Date(), context = context(for: question)
        let ranked = matcher.rank(question), options = ranked.filter { !$0.0.isOpen && $0.1 >= 0.3 }.prefix(3).map(\.0)

        // Asked as it is written down: there at once, and the AI still looks at it.
        if isOpen || !aiOn, let entry = matcher.clear(ranked, question), !entry.isOpen {
            place(Card(question: question, entry: entry, options: options))
        }
        func nearest(failed: Bool) {
            if asks, isOpen { place(Card(failed: failed, question: question, options: options)) }
        }
        guard aiOn else { return nearest(failed: false) }

        var written: UUID?  // the card in which the answer is growing
        func reply(_ text: String, _ done: Bool) {
            if let written {
                return edit(written) { card in
                    card.thinking = !done
                    if !text.isEmpty, !text.hasPrefix("#") { card.ai = text } else if done { (card.ai, card.failed) = (nil, true) }
                }
            }
            guard mine == ticket else { return }
            if text.hasPrefix("#more") {
                waitForTheRest(mine) { self.helpers.answers.ask(question, after: context, force: true, reply) }
            } else if text.hasPrefix("#same"), card == nil, pending == nil {
                helpers.answers.ask(question, after: context, force: true, reply)
            } else if text.hasPrefix("#none") || text.hasPrefix("#same") {
                return  // nothing to answer, or what stands there is still right
            } else if let entry = tagged(text) {
                place(Card(question: question, entry: entry, options: options.leading(with: entry)))
            } else if text.isEmpty || text.hasPrefix("#") {
                nearest(failed: text.isEmpty)
            } else {
                log("first word \(Int(asked.ago * 1000))ms after it was asked")
                let new = Card(question: question, options: options, ai: text, thinking: !done)
                written = new.id
                place(new)
            }
        }
        helpers.answers.ask(question, after: context, lazy: !asks || turn.card != nil, reply)
    }

    /// The answer to this turn. A better one takes its place.
    private func place(_ new: Card) {
        if let entry = new.entry, [card, pending].contains(where: { $0?.id == turn.card && $0?.entry?.id == entry.id }) { return }
        let old = turn.card
        turn.card = new.id
        offer(new, over: old)
    }

    /// The AI takes the sentence for a half. When nothing more comes it was whole, and the answer is only late.
    private func waitForTheRest(_ mine: Int, _ ask: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, mine == self.ticket, self.aiOn else { return }
            if self.ears.them.lastVoice.ago < 1 { self.waitForTheRest(mine, ask) } else { ask() }
        }
    }

    // MARK: What was said before

    /// What goes with a question: the question and answer just before it. The turns before those come along only when the other side
    /// points back to them ("you mentioned the bank project earlier"), so every other question costs, takes and gets what it always did.
    func context(for question: String) -> String {
        let earlier = question.matches(language.back) ? earlier : ""
        guard !earlier.isEmpty else { return context }
        return "earlier in this meeting, oldest first: \(earlier)" + (context.isEmpty ? "" : " And right before this, \(context)")
    }

    /// The last five answered questions but the very last: what was asked, what he really said, and what was on screen when he was not heard.
    private var earlier: String {
        var turns: [(asked: String, shown: String, said: String)] = []
        for event in timeline.suffix(100) {
            switch event.kind {
            case .them:
                // Remarks and halves of a question belong to the question they lead to.
                if let open = turns.last, open.said.isEmpty, open.shown.isEmpty {
                    turns[turns.count - 1].asked += " " + event.text
                } else {
                    turns.append((event.text, "", ""))
                }
            case .me where !turns.isEmpty: turns[turns.count - 1].said += " " + event.text
            case .shown where !turns.isEmpty: turns[turns.count - 1].shown = (event.points ?? []).joined(separator: ", ")
            default: break
            }
        }
        let before = turns.filter { !$0.said.isEmpty || !$0.shown.isEmpty }.dropLast(context.isEmpty ? 0 : 1).suffix(5).enumerated().map {
            number, turn in
            "\(number + 1). asked: \"\(turn.asked.suffix(160))\""
                + (turn.said.size < 8 && !turn.shown.isEmpty ? " On his screen: \(turn.shown.prefix(120))" : "")
                + (turn.said.isEmpty ? "" : " He said: \"\(turn.said.dropFirst().prefix(260))\"")
        }
        return discreet(before.joined(separator: " "))
    }

    // MARK: Prepared answers

    /// "#intro" or "#intro #why_us" -> the prepared answer, or both in one.
    private func tagged(_ reply: String) -> Entry? {
        guard reply.hasPrefix("#") else { return nil }
        let found = reply.split(separator: "#").compactMap { part in
            entries.first { $0.id == part.prefix { $0.isLetter || $0.isNumber || $0 == "_" } }
        }
        guard found.count > 1, found[0].id != found[1].id else { return found.first }
        return found[0].followed(by: found[1])
    }
}
