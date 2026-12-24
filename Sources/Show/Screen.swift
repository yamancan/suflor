import Foundation

/// Which card is on screen, which one waits, and what the keys do.
extension Model {
    // MARK: Changing the card

    func show(_ new: Card?) {
        tip = ""
        answerStarted = nil
        saidWords = 0
        if var old = card, old.id != new?.id, !old.body.isEmpty {
            old.leftAt = follower.finished ? 0 : line
            lastContext = describe(old)
            history = history.suffix(9) + [old]
        }
        if new != nil {
            myAnswer = ""
        }
        card = new
        line = 0
        follower = Follower(new.map(script) ?? [], after: follower)
    }

    /// Once the user has started answering, a new question takes over by itself. Before that it waits, so an answer he still needs is not lost.
    func offer(_ new: Card, over replaced: UUID? = nil) {
        // What still waits is not lost: ⌥← finds it.
        history += (later + [pending].compactMap(\.self)).filter { $0.id != replaced && !$0.body.isEmpty }
        later = []
        explain(new.question)
        listOpen = false  // a list left open would hide the question
        // Without his microphone nobody knows whether he has begun.
        let isFree = !new.body.isEmpty && (answered || running && ears.soundOn && !ears.micOn)
        if card.map({ isFree || $0.id == replaced && line == 0 || $0.body.isEmpty && !$0.thinking }) ?? true {
            pending = nil
            if let replaced, card?.id == replaced { card = nil }  // the answer to half a question is none to go back to
            show(new)
        } else {
            pending = new
        }
    }

    /// Changes a card in place, on screen or waiting. The reader keeps his line while an answer is still being written.
    func edit(_ id: UUID, _ change: (inout Card) -> Void) {
        if var new = card, new.id == id {
            let old = new
            change(&new)
            card = new
            if new.body == old.body { return }
            if new.entry?.id == old.entry?.id {
                follower.update(script(new))
            } else {
                line = 0
                follower = Follower(script(new), after: follower)
            }
        } else if pending?.id == id {
            change(&pending!)
        } else if let i = history.firstIndex(where: { $0.id == id }) {
            change(&history[i])
        } else if let i = later.firstIndex(where: { $0.id == id }) {
            change(&later[i])
        }
    }

    private func script(_ card: Card) -> [String] { sentences(card.body) }

    // MARK: What a follow-up question refers to

    /// The question and answer that "tell me more about that" means. Sent along with each question: the lines remember nothing.
    var context: String {
        var text = lastContext
        if let card, !card.body.isEmpty { text = describe(card) }
        if let pending {
            text += " Then they asked: \"\(pending.question.suffix(300))\", and he has not answered that yet."
        }
        return text
    }

    private func describe(_ card: Card) -> String {
        var text = "they asked: \"\(card.question.suffix(300))\""
        text += " His answer on screen: \"\(card.body.prefix(700))\""
        if !myAnswer.isEmpty { text += " What he said: \"\(myAnswer.suffix(500))\"" }
        return discreet(text)
    }

    /// The next question has nothing to do with the last one.
    func stopContext() {
        turn = Turn()
        myAnswer = ""
        lastContext = ""
    }

    // MARK: Keys and clicks

    /// The waiting question, or an empty screen.
    func advance() {
        if listOpen {
            if entries.indices.contains(listIndex) { pick(entries[listIndex]) }
        } else {
            show(pending)
            pending = later.popLast()
        }
    }

    /// ⌥→: the next question. The waiting one, otherwise this answer is put away.
    func forward() { advance() }

    /// ⌥← or the arrow at the top left: the answer before this one, at the line he left. The current one waits.
    func back() {
        guard !listOpen, let old = history.popLast() else { return }
        let now = card
        let rest = history
        show(old)
        history = rest
        jump(old.leftAt)
        guard let now else { return }
        if let pending { later.append(pending) }
        pending = now
    }

    /// ⌥↑ and ⌥↓: the line before or the next one. Of the points the last one comes back, or the next one is said. In the list another row.
    func move(_ step: Int) {
        if listOpen {
            if !entries.isEmpty { listIndex = (listIndex + step + entries.count) % entries.count }
        } else if settings.mode == .subtitles {
            if step > 0, card != nil { settings.help(1) }  // the answer is there, only not shown
        } else if settings.mode == .points, !cues.isEmpty {
            if let cue = step > 0 ? cues.first(where: { !$0.covered }) : cues.last(where: \.covered) { mark(cue) }
        } else if let card {
            jump(min(max(0, line + step), max(0, sentences(card.body).count - 1)))
        }
    }

    func jump(_ to: Int) {
        line = to
        follower.jump(to)
        saidWords = 0
    }

    /// The next prepared answer that could fit.
    func option(_ step: Int) {
        guard var new = card, !new.options.isEmpty else { return }
        if new.ai != nil { return pick(new.options[0]) }  // a card of its own: the written answer is still behind ⌥←
        if new.entry != nil { new.index = (new.index + step + new.options.count) % new.options.count }
        new.choose(new.options[new.index])
        ticket += 1  // his choice: nothing that is still on its way takes it away
        turn.card = nil
        show(new)
    }

    func pick(_ entry: Entry) {
        listOpen = false
        ticket += 1
        // A card of its own, so that going back finds the one before.
        var new = Card(question: card?.question ?? entry.title, options: card?.options ?? [entry])
        new.choose(entry)
        show(new)
    }

    var canClose: Bool { choosing || card != nil || listOpen || !error.isEmpty }

    /// What is on the panel tells him to open the list: then one click does.
    var needsList: Bool {
        !listOpen && (!running && !error.isEmpty || card.map { $0.body.isEmpty && $0.options.isEmpty && !$0.thinking } ?? false)
    }

    /// Back to the small strip in one step. ⌥← still brings the answers back.
    func close() {
        if choosing, !listOpen { return decline() }  // what was on screen before it asked comes back
        ticket += 1
        if choosing { decline() }
        error = ""
        listOpen = false
        show(nil)
        if let pending { history.append(pending) }
        pending = nil
    }

    /// The second click of a double click would open the list right after the answer closed.
    func firstClick() -> Bool {
        defer { clicked = Date() }
        return clicked.ago > 0.5
    }

    func toggleList() {
        error = ""
        listOpen.toggle()
        if !listOpen, card == nil, pending != nil {
            show(pending)
            pending = nil
        }
    }
}
