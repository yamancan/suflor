import AVFoundation

/// `--call`: from the question which meeting this is to the report. `--meeting`: what happens while it listens.
/// `--turns`: where one question ends and the next begins. The call is only pretended
/// and the AI always says the same. Three parts, side by side, because the app waits for seconds and so do they.
func checkCall(_ part: @escaping @MainActor (Model, String, URL, Wait) async -> Void) {
    Task { @MainActor in
        let port = 30_000 + Int(getpid()) % 9000, asked = Store.home.appendingPathComponent("asked.txt"), tag = "where_do_you_see_yourself_in_5"
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["python3", resource("../../../tests/fake_ai.py").path, "\(port)", "#" + tag, asked.path]
        try! server.run()
        setenv("SUFLOR_API", "http://127.0.0.1:\(port)", 1)
        defer { server.terminate(); exit(0) }

        _ = sample(
            "Northquay",
            answers: sampleAnswers + "\n## Where do you see yourself in 5 years?\n> Future plans?\n> Your next step?\nI want to run **two hubs**.\n")
        _ = sample(
            "Rival", index: sampleIndex.replacingOccurrences(of: "Northquay", with: "Rival"),
            answers: sampleAnswers.replacingOccurrences(of: "Valencia", with: "Lisbon"),
            notes: sampleNotes.mapValues { $0.replacingOccurrences(of: "Valencia", with: "Lisbon") })
        Briefs.shared.look()
        Store.chosen = "Northquay"
        let m = Model()
        for ear in [m.ears.them, m.ears.me] { ear.cloud.host = "ws://127.0.0.1:9" }
        m.reload()
        func wait(_ seconds: Double, until done: () -> Bool = { false }) async {
            let start = Date()
            while !done(), start.ago < seconds { try? await Task.sleep(for: .milliseconds(50)) }
        }
        m.call.asksAfter = 0
        m.recorder.stillPlays = { false }
        await part(m, tag, asked, wait)
    }
    RunLoop.main.run()
}

typealias Wait = (Double, () -> Bool) async -> Void

@MainActor func checkChoosing(_ m: Model, _ asked: URL, _ wait: Wait) async {
    // Without a key
    m.recorder.inCall = { true }
    await wait(6) { m.choosing }
    report(m.choosing && !m.running, "a call begins: it asks and hears nothing yet")
    m.begin(with: "Northquay")
    await wait(4.5) { false }
    report(!m.choosing && !m.running && m.error.contains("key"), "without a key it says so, and does not ask again and again")
    m.recorder.inCall = { false }
    await wait(2.5) { false }
    // It asks, and the call ends
    Keys.set("check", for: .openRouter)
    (m.hidden, m.listOpen) = (true, true)
    m.recorder.inCall = { true }
    await wait(6) { m.choosing }
    report(m.choosing && !m.hidden && !m.listOpen, "the next call: it asks again, also when the panel was hidden or the list open")
    m.hidden = true
    m.recorder.inCall = { false }
    await wait(4) { !m.choosing }
    report(!m.choosing, "nobody answered and the call is over: the question goes away")
    // The other brief: nothing of the first one goes along
    m.forget()
    Store.chosen = "Rival"
    m.reload()
    try? Data().write(to: asked)
    m.call.begin()
    m.start()
    m.handle("What would you like to know about our warehouse here?", ended: Date())
    await wait(3) { false }
    let sent = (try? String(contentsOf: asked, encoding: .utf8)) ?? ""
    report(
        sent.contains("Rival") && !sent.contains("two hubs") && !sent.contains("life look like") && !sent.contains("Valencia"),
        "nothing of the meeting before goes to the AI")
    m.stop()
    report(m.error.isEmpty, "stopped by hand: no message stays [\(m.error)]")
    // Afterwards
    let used = Session.Used(Current(Briefs.shared["Northquay"]))
    report(
        Prompt.report(used).contains("Lucía Ferrer, a Spanish speaker") && Prompt.report(used).contains("Regional Operations Lead"),
        "a report knows whose call it was")
    let old = #"{"folder":"x","started":"2026-01-01T10:00:00.000Z","interview":"Old","mock":false,"audio":false}"#
    report((try? Session.decoder.decode(Session.self, from: Data(old.utf8)))?.interview == "Old", "a call kept by the version before opens")
}

@MainActor func checkListening(_ m: Model, _ tag: String, _ wait: Wait) async {
    Keys.set("check", for: .openRouter)
    m.recorder.inCall = { false }
    // Listening, started before the call. No real sound: the checks never open the microphone.
    m.call.begin()
    m.start()
    await wait(1) { false }
    m.handle("So in some years from now, what would your life look like?", ended: Date())
    await wait(4) { m.card?.entry?.id == tag }
    report(m.card?.entry?.id == tag, "a question with a number in it is found by the AI")
    func fresh() {
        m.pending = nil
        m.show(nil)
        m.stopContext()
    }
    // The recognizer's last word came after the question was handed over
    fresh()
    m.handle("Which part of our SLOW warehouse interests you?", ended: Date())
    await wait(3) { m.card != nil }
    let guess = m.card?.id
    m.correct("Which part of our SLOW warehouse interests you?")
    await wait(0.5) { false }
    let stays = guess != nil && m.card?.id == guess
    m.correct("Which part of our SLOW warehouse interests you least?")
    await wait(3) { m.card?.id != guess }
    report(
        stays && m.card?.question == "Which part of our SLOW warehouse interests you least?",
        "a last word that comes late: the whole question is asked again")
    // No question mark, no prepared answer: it is shown while it is written
    await wait(4) { m.card?.thinking == false }
    fresh()
    m.handle("Tell me about the SLOW part of your work over there.", ended: Date().addingTimeInterval(-9))
    await wait(4) { m.card?.body.isEmpty == false }
    let begun = m.card?.body ?? ""
    await wait(4) { m.card?.thinking == false }
    let whole = m.card?.body ?? ""
    report(
        !begun.isEmpty && begun.count < whole.count && whole.contains("the end."),
        "\"Tell me about...\": the first words are there before the last [\(begun)]")
    fresh()
    m.handle("Where will you be, and TWICE as SLOW?", ended: Date())
    await wait(4) { m.card?.ai != nil }
    report(m.card?.ai != nil, "two things asked, one of them prepared: an answer to both is written [\(m.card?.entry?.id ?? "-")]")
    await wait(4) { m.card?.thinking == false }
    // The AI is stuck
    fresh()
    let since = Date()
    m.handle("What is SLOW and STUCK here?", ended: since)
    await wait(6) { m.card?.body.isEmpty == false }
    report(m.card?.ai != nil && since.ago < 4.5, "a stuck answer is asked for again [\(Int(since.ago * 1000)) ms]")
    // A question in pieces
    fresh()
    m.handle("Did we think about the SLOW, um...", ended: Date())
    await wait(0.6) { false }
    let half = m.card?.body ?? ""
    m.handle("Better names?", ended: Date())
    await wait(4) { m.card?.body.isEmpty == false && m.card?.thinking == false }
    report(
        half.isEmpty && m.card?.question == "Did we think about the SLOW, ... Better names?" && m.card?.ai != nil,
        "a pause in the middle: no answer to the half, one to the whole [\(half) | \(m.card?.question ?? "")]")
    let shown = m.card?.id, before = m.history.count
    m.handle("Take your time, all the SAME.", ended: Date())
    await wait(1) { false }
    report(m.card?.id == shown && m.pending == nil && m.history.count == before, "a few kind words after it change nothing")
    m.follow("Yes, we did.", ended: true)
    m.handle("Why SLOW?", ended: Date())
    await wait(3) { m.card?.id != shown }
    report(m.card?.question == "Why SLOW?", "after a short answer the next question comes up, however short it is [\(m.card?.question ?? "-")]")
    fresh()
    m.handle("What do you say to the SLOW...", ended: Date())
    await wait(1) { false }
    let early = m.card?.body ?? ""
    await wait(4) { m.card?.body.isEmpty == false }
    report(early.isEmpty && m.card?.ai != nil, "it was taken for a half and nothing more comes: answered after all [\(early)]")
    fresh()
    m.recorder.inCall = { true }
    await wait(2.5) { false }
    m.ears.restart()
    await wait(4.5) { false }
    report(!m.choosing && m.running, "a restart in the middle of a call asks nothing")
    // Muted, then really over
    m.recorder.stillPlays = { true }
    m.recorder.inCall = { false }
    await wait(8) { false }
    m.recorder.inCall = { true }
    await wait(2.5) { false }
    report(m.running && !m.choosing, "the app let go of the microphone while its sound went on: the same call")
    m.recorder.stillPlays = { false }
    m.recorder.inCall = { false }
    await wait(10) { false }  // it looks every two seconds and believes it after five
    m.recorder.inCall = { true }
    await wait(5) { m.choosing }
    report(!m.running && m.choosing, "another call right after it: it stops and asks")
    report(!m.error.contains("No connection"), "stopping is no lost connection [\(m.error)]")
    // A new brief while it starts again, and a stop with a line that is really open
    let server = Process(), port = 40_000 + Int(getpid()) % 9000
    server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    server.arguments = ["python3", resource("../../../tests/fake_ear.py").path, "\(port)", "ok"]
    server.standardOutput = FileHandle.nullDevice
    try! server.run()
    defer { server.terminate() }
    for ear in [m.ears.them, m.ears.me] { ear.cloud.host = "ws://127.0.0.1:\(port)" }
    m.recorder.inCall = { false }
    m.call.refuse()
    m.call.begin()
    m.start()
    m.ears.restart()
    m.reload()
    await wait(6) { m.helpers.analyst.ready && m.ears.them.cloud.open }
    report(m.helpers.analyst.ready, "the brief was saved while listening started again: the AI is there")
    report(m.ears.them.cloud.open, "the line is open")
    m.stop()
    await wait(1) { false }
    report(m.error.isEmpty, "stopping an open line is no lost connection [\(m.error)]")
}
