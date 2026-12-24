import Foundation

/// `--turns`: where one question ends and the next begins, and what is on screen when something goes wrong.
@MainActor func checkTurns(_ m: Model, _ tag: String, _ wait: Wait) async {
    Keys.set("check", for: .openRouter)
    m.recorder.inCall = { false }
    m.call.begin()
    m.start()
    await wait(1) { m.helpers.answers.ready }
    func fresh() {
        m.pending = nil
        m.show(nil)
        m.stopContext()
    }
    func say(_ text: String) { m.handle(text, ended: Date()) }

    say("Could you tell me about that?")
    await wait(2) { m.card != nil }
    report(m.card != nil, "a question of small words only is asked too")
    fresh()
    say("Interesting project you had, NONE.")
    await wait(1) { false }
    let quiet = m.card == nil
    m.turn.pieces = ["Interesting project you had."]
    say("Can you tell me about it?")
    await wait(2) { m.card != nil }
    report(quiet && m.card != nil, "a remark becomes a question with a few small words")
    fresh()
    say("Hi, how was your trip, NONE?")
    await wait(1) { false }
    m.follow("Fine, thanks.", ended: true)
    say("Why SLOW?")
    await wait(3) { m.card != nil }
    report(m.card?.question == "Why SLOW?", "small talk he has replied to is no part of the next question [\(m.card?.question ?? "-")]")
    await wait(4) { m.card?.thinking == false }
    m.close()
    m.follow("Because I like it there.", ended: true)
    say("How SLOW is it?")
    await wait(3) { m.card != nil }
    report(
        m.card?.question == "How SLOW is it?", "he closed the answer and spoke freely: the next question stands alone [\(m.card?.question ?? "-")]")
    await wait(4) { m.card?.thinking == false }

    // What he sees when something goes wrong
    fresh()
    var since = Date()
    say("What is SLOW when they HANG?")
    await wait(6) { m.card?.body.isEmpty == false }
    report(m.card?.ai != nil && since.ago < 4, "the one who chooses is stuck: the written answer is not held back [\(Int(since.ago * 1000)) ms]")
    await wait(4) { m.card?.thinking == false }
    fresh()
    say("What is SLOW about a CUT?")
    await wait(6) { m.card?.thinking == false }
    report(m.card?.body.contains("the end.") == true, "an answer that breaks off is asked for again [\(m.card?.body ?? "-")]")
    fresh()
    say("What is SLOW and LATE?")
    await wait(6) { m.card?.thinking == false }
    report(
        m.card?.thinking == false && m.card?.body.contains("the end.") == true,
        "the first to speak breaks off after the other was done: that one is shown")
    fresh()
    m.pick(m.entries[1])
    m.show(nil)
    say("And is it still the SAME for SLOW?")
    await wait(3) { m.card != nil }
    report(m.card?.ai != nil, "\"go on with what is on the screen\", and nothing is there: an answer is written")
    await wait(4) { m.card?.thinking == false }

    // What he chose or is reading stays
    fresh()
    say("Tell me about yourself.")
    await wait(0.1) { false }
    let first = m.card?.entry?.id
    m.card?.options = m.entries
    m.option(1)
    let chosen = m.card?.entry?.id
    say("Just from the beginning.")
    await wait(1.5) { false }
    report(
        first != nil && chosen != first && m.card?.entry?.id == chosen,
        "the answer he picked himself is not taken away [\(first ?? "-"), \(chosen ?? "-")]")
    m.aiOn = false
    fresh()
    m.pick(m.entries[1])
    m.follow(m.entries[1].answer.split(separator: " ").prefix(5).joined(separator: " "), ended: true)
    let reading = m.card?.id
    say("And that was at Acme, right?")
    await wait(0.3) { false }
    report(m.card?.id == reading, "an empty card never takes the place of an answer he is giving")
    m.aiOn = true

    // A brief is saved while a question is on its way
    fresh()
    say("What is SLOW over there?")
    m.reload()
    await wait(4) { m.card?.body.isEmpty == false }
    report(m.card?.ai != nil, "the brief is saved while the answer is on its way: it still comes")

    // Without the AI
    Keys.set("", for: .openRouter)
    fresh()
    say("So what I would like to ask is?")
    await wait(1) { m.card != nil }
    say("Tell me about yourself.")
    await wait(1) { m.card?.entry != nil }
    report(m.card?.entry?.id == "can_you_introduce_yourself", "nobody can be reached: a prepared answer still comes for a question in pieces")

    // Without his microphone only time ends a turn
    Keys.set("check", for: .openRouter)
    fresh()
    say("What is SLOW?")
    await wait(4) { m.card?.thinking == false }
    since = Date()
    await wait(16) { false }
    say("Who is SLOW?")
    await wait(3) { (m.pending ?? m.card)?.question.contains("Who") == true }
    report(
        (m.pending ?? m.card)?.question == "Who is SLOW?",
        "long after the last word it is another question [\((m.pending ?? m.card)?.question ?? "-")]")
}
