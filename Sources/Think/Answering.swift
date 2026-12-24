import Foundation

/// While the user speaks: where he is in the answer, what he left out, and when he is done.
extension Model {
    /// His own words, as they come (`ended` false) and when a sentence is over.
    func follow(_ text: String, ended: Bool) {
        talk.hear(text, mine: true, ended: ended)
        let own = follower.own(text)  // the end of the answer before is none to this question
        if ended {
            if !own.isEmpty { myAnswer += (myAnswer.isEmpty ? "" : " ") + own }
            if !text.isEmpty { happened(.me, text) }
        }
        // His turn now: what comes next is another question. "Mm-hmm" does not end theirs.
        if card == nil || turn.card == nil, ended, text.wordCount > 1 { turn = Turn() }
        guard card != nil else { return }
        let now = follower.hear(text, ended: ended)
        if turn.card != nil, answered { turn = Turn() }
        hearCues(ended ? myAnswer : myAnswer + " " + own)
        if answerStarted == nil, follower.total >= 3 { answerStarted = Date() }
        if now > line {
            line = now
        }
        if saidWords != follower.place { saidWords = follower.place }
    }

    /// Ten times a second: everything that depends on silence. Values are set only when they change, or the panel would redraw each time.
    func beat() {
        let quiet = ears.me.lastVoice.ago
        follower.told = settings.mode == .points && !cues.isEmpty ? cues.allSatisfy(\.covered) : nil
        if talking != (quiet < 0.6) { talking = quiet < 0.6 }
        if ears.loudness.me > 0, quiet > 0.6 { ears.loudness.me = 0 }
        let long = answerStarted.map { $0.ago > 1.3 * Double(max(15, plannedSeconds)) } ?? false
        if isLong != long { isLong = long }
        if !tip.isEmpty, ears.them.lastVoice > tipAt { tip = "" }  // the other side speaks: the reminder is late
        remind(quiet)
        // Read to the end and gone quiet: make room for the next question. In his own words the last cue is not yet the last sentence.
        let enough = follower.told == nil ? 1.6 : 3
        if let card, !card.thinking, follower.finished, quiet > enough, card.coveredAt.ago > enough {
            show(pending)
            pending = nil
        }
    }

    private var plannedSeconds: Int { card?.ai == nil ? card?.entry?.sec ?? 40 : 40 }

    // MARK: The point he left out

    /// He stopped before covering everything: one short reminder. Asked after one quiet second and shown after two, because a breath is not a silence.
    private func remind(_ quiet: Double) {
        guard settings.reminds, aiOn, helpers.coach.ready, quiet > 1, ears.them.lastVoice.ago > 1.5 else { return }
        guard let card, card.id != remindedFor, !card.isBridge, !card.thinking else { return }
        guard !follower.finished, follower.total >= 12 else { return }
        remindedFor = card.id
        let asked = Date()
        /// Still the same answer, and nobody has spoken since. If he went on, he may have said it: look again at the next pause.
        func stillFits() -> Bool {
            guard self.card?.id == card.id, ears.them.lastVoice < asked else { return false }
            if ears.me.lastVoice > asked { remindedFor = nil }
            return ears.me.lastVoice <= asked
        }
        missing(card, myAnswer) { [weak self] point in
            guard let self, !point.isEmpty, stillFits() else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 2 - self.ears.me.lastVoice.ago)) {
                guard stillFits() else { return }
                self.tip = point
                self.tipAt = Date()
            }
        }
    }

    /// The most important point he has not said, or nothing. the AI only picks a number, so it cannot make one up, and never a cue the Mac has heard.
    func missing(_ card: Card, _ said: String, _ found: @escaping (String) -> Void) {
        let cues =
            card.id == self.card?.id && !self.cues.isEmpty ? self.cues : card.keys.map { Cue(text: $0, line: 0, keys: [$0]) }
        let points = cues.flatMap { cue in cue.keys.map { (key: $0, cue: cue.text, covered: cue.covered) } }
        guard card.keys.count > 1, points.contains(where: { !$0.covered }) else {
            found("")
            return
        }
        let list = points.enumerated().map { "\($0.offset + 1). \($0.element.key)\($0.element.covered ? " (covered)" : "")" }
        helpers.coach.ask(discreet("Question: \(card.question)\nKey points:\n\(list.joined(separator: "\n"))\nHe said: \(said)")) { text, done in
            guard done else { return }
            // Now and then it thinks aloud first: the number it settles on comes last.
            let number = text.split { !$0.isNumber }.last.flatMap { Int($0) } ?? 0
            found(points.indices.contains(number - 1) && !points[number - 1].covered ? points[number - 1].cue : "")
        }
    }
}
