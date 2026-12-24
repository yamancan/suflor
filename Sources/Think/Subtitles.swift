import Foundation

/// The translation of everything the other side says, and the points of a question. On lines of their own: whatever happens here, an answer
/// never waits.
extension Model {
    /// The question of a card: written beforehand for prepared answers, translated on the side otherwise, English until then.
    func title(_ card: Card) -> String {
        return translates ? translations[key(card.question)] ?? card.question : card.question
    }

    /// What this question asks for. Empty until the AI has read it.
    func asked(_ card: Card) -> [String] { points[key(card.question)] ?? [] }

    /// A question gets its translation and its points, each from its own line.
    func explain(_ question: String) {
        translate(question)
        let key = key(question)
        guard aiOn, helpers.analyst.ready, points[key] == nil, explaining.insert("points " + key).inserted else { return }
        helpers.analyst.ask(question, after: context(for: question)) { [weak self] reply, done in
            guard let self, done else { return }
            self.explaining.remove("points " + key)
            let found = reply.split(separator: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            // Labels, not sentences: when it begins to talk there is nothing to show.
            guard !reply.hasPrefix("#"), !reply.contains("NONE"), let first = found.first, first.count > 2,
                found.allSatisfy({ $0.count < 45 && $0.wordCount < 7 })
            else { return }
            self.points[key] = Array(found.prefix(3))
        }
    }

    /// Every sentence is translated once, unless he reads its language anyway.
    func translate(_ text: String) {
        let key = key(text)
        guard translates, aiOn, helpers.translator.ready, translations[key] == nil, explaining.insert(key).inserted else { return }
        helpers.translator.ask("Translate this piece of the speech: \"\(text)\"") { [weak self] reply, done in
            if done { self?.explaining.remove(key) }
            if done, reply.count > 2, !reply.matches(#"^[#\[(-]"#) { self?.translations[key] = reply }
        }
    }

    /// One finished piece of the chat, in its order. None is dropped, however long he talks: when the AI is away for a moment it is asked again.
    func translatePiece(_ piece: String, tries: Int = 0) {
        let key = Talk.key(piece)
        guard translates, aiOn, talk.translations[key] == nil, piece.wordCount >= 3, tries < 8 else { return }
        let again = { [weak self] in DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.translatePiece(piece, tries: tries + 1) } }
        guard helpers.translator.ready else { return again() }
        helpers.translator.ask("Translate this piece of the speech: \"\(piece)\"") { [weak self] reply, done in
            guard done else { return }
            if reply.isEmpty { return again() }
            if reply.count > 1, !reply.matches(#"^[#\[(-]"#) { self?.talk.translations[key] = reply }
        }
    }

    /// The sentence he is in the middle of, again and again on a line of its own: the subtitle runs about a second behind his voice
    /// instead of waiting for the end of the sentence.
    func translateGrowing() {
        guard translates, aiOn, helpers.draftTranslator.ready, helpers.draftTranslator.idle, let now = talk.growing else { return }
        let count = now.text.wordCount
        guard now.id != drafted.id || count >= drafted.count + 2 else { return }
        drafted = (now.id, count)
        helpers.draftTranslator.ask("He is still speaking. Translate what he has said so far: \"\(now.text)\"") { [weak self] reply, done in
            guard let self, done else { return }
            if reply.count > 1, !reply.matches(#"^[#\[(-]"#) { self.talk.draft(reply, for: now.id) }
            self.translateGrowing()  // he went on meanwhile
        }
    }

    private func key(_ text: String) -> String { Follower.split(text).joined(separator: " ") }
}
