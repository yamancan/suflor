/// The AI: a line for every job, so none waits for another. Made anew with every brief, because the instructions are made from it.
struct Helpers {
    let answers: AnswerPair
    /// What a question asks for.
    let analyst = Line(.quick, Prompt.analystPrompt)
    /// What he has left out.
    let coach = Line(.quick, Prompt.coachPrompt)
    /// The chat, so a long talk never holds up a question, and the sentence that is still being said.
    let translator = Line(.quick, Prompt.chatPrompt), draftTranslator = Line(.quick, Prompt.chatPrompt)

    init(_ entries: [Entry], facts: String) {
        let numbers = Numbers.all(in: facts, language.code).union(["100"])
        answers = AnswerPair(entries: entries, facts: facts, numbers: numbers)
    }

    private var always: [Line] { [answers.router, answers.writer, analyst] }
    private var translators: [Line] { [translator, draftTranslator] }

    /// None is kept warm for work that is switched off.
    func start(_ settings: Settings) {
        always.forEach { $0.start() }
        settings.reminds ? coach.start() : coach.stop()
        translators.forEach { settings.translates ? $0.start() : $0.stop() }
    }
    func stop() { (always + translators + [coach]).forEach { $0.stop() } }
}
