import Foundation

/// What the AI is told (see Prompts) and what is taken out of its replies.
enum Prompt {
    // MARK: What must never reach the screen

    /// The AI talking about its instructions instead of answering.
    private static let aboutItself =
        #"^(I'm set up|Per the|I'm not sure (this|that)|This (message|is not|isn't)|Based on the (rules|instructions))|"#
        + #"\b(this message|an? (interview|meeting) question|prepared (answer|tag)|my instructions|misheard|/clear)\b"#

    static func clean(_ text: String) -> String {
        // Whatever it thinks aloud before the bridge is no part of it.
        let text = text.range(of: Card.bridge).map { String(text[$0.lowerBound...]) } ?? text
        // A bridge that ends in a tag means the prepared answer.
        if text.hasPrefix(Card.bridge), let tag = text.range(of: #"#[a-z0-9_]+\s*$"#, options: .regularExpression) {
            return String(text[tag])
        }
        if text.matches(aboutItself) { return "#none" }
        guard text.matches("facts"), !text.hasPrefix("#") else { return text }
        // The internal word "FACTS": the whole sentence is dropped.
        return sentences(text).filter { !$0.matches(#"\bfacts\b"#) }.joined(separator: " ")
    }
    /// Without the sentences that hold a number nobody gave. Nothing left: there is no answer.
    static func honest(_ text: String, _ known: Set<String>) -> String {
        guard !text.hasPrefix("#") else { return text }
        if text.hasPrefix(Card.bridge) {  // it stays marked as one, whatever is left of it
            let rest = honest(text.dropFirst(Card.bridge.count).trimmingCharacters(in: .whitespaces), known)
            return rest.isEmpty || rest.hasPrefix("#") ? "#unknown" : Card.bridge + " " + rest
        }
        func isMadeUp(_ text: String) -> Bool { Numbers.all(in: text, language.code).contains { (Double($0) ?? 0) >= 10 && !known.contains($0) } }
        guard isMadeUp(text) else { return text }
        let kept = sentences(text).filter { !isMadeUp($0) }.joined(separator: " ")
        return kept.isEmpty ? "#unknown" : kept
    }
}

/// Two models on separate lines. the quick model decides which prepared answer fits; the writer writes the answer when none does. Either one can fail alone.
final class AnswerPair {
    let router: Line, writer: Line
    /// What the quick model may decide. For anything else, also a known question without an answer, the writer is needed.
    private let decisions: Set<String>, numbers: Set<String>

    /// `numbers`: those he or his files have given.
    init(entries: [Entry], facts: String, numbers: Set<String>) {
        decisions = Set(entries.filter { !$0.isOpen }.map(\.id) + ["none", "more", "same"])
        self.numbers = numbers
        router = Line(.quick, Prompt.routerPrompt(entries: entries))
        writer = Line(.writing, Prompt.writerPrompt(entries: entries, facts: facts))
    }

    var ready: Bool { router.ready && writer.ready }

    /// `lazy`: the writer starts only after the quick model says no prepared answer fits. `force`: skip the quick model, an answer is needed.
    /// Nothing after 2.5 seconds, or no use: the writer is asked once more, and the first to speak is heard. A stuck line costs seconds, not
    /// the answer.
    // Later: a discarded answer still runs to its end; stop it if that ever costs too much
    func ask(_ question: String, after context: String = "", lazy: Bool = false, force: Bool = false, _ reply: @escaping Reply) {
        let known = numbers.union(Numbers.all(in: question, language.code)), decisions = decisions
        var tag: String? = force ? "#new" : nil
        var answer = "", answered = false, over = false
        var asked = 0, speaker = 0
        var ended = 0, spare = ""  // whole, from the one who was not the first to speak

        func write() {
            asked += 1
            let mine = asked
            writer.ask(question, after: context) { text, done in
                let text = Prompt.honest(text, known), isUseless = text.isEmpty || text == "#unknown"
                if speaker == 0, !isUseless { speaker = mine }
                if done, isUseless, speaker == mine || speaker == 0 {  // also when it broke off halfway
                    ended += 1
                    (answer, answered, speaker) = (spare, !spare.isEmpty || asked == 2 && ended == 2, 0)
                    if asked < 2 { return write() }
                } else if speaker == mine, !isUseless {
                    (answer, answered) = (text, done)
                } else if done {
                    ended += 1
                    spare = isUseless ? "" : text
                }
                merge()
            }
        }
        func merge() {
            guard !over, let tag else { return }
            if tag != "#new" {
                over = true
                reply(tag, true)
            } else if asked == 0 {
                write()
            } else if answered || !answer.isEmpty && !answer.hasPrefix("#") && !Card.bridge.hasPrefix(answer) {
                over = answered
                reply(answer, answered)
            }
        }
        if !force {
            router.ask(question, after: context) { text, done in
                guard done, tag == nil else { return }
                // Two things asked and only one of them prepared: that is a new answer.
                let tags = text.split(separator: "#").map { String($0.prefix { $0.isLetter || $0.isNumber || $0 == "_" }) }
                tag = text.hasPrefix("#") && !tags.isEmpty && decisions.isSuperset(of: tags) ? text : "#new"
                merge()
            }
        }
        if force || !lazy { write() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard !over else { return }
            tag = tag ?? "#new"
            if speaker == 0, asked < 2 { write() }
            merge()
        }
    }
}
