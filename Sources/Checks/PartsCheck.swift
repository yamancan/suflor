import AVFoundation
import SwiftUI

/// `--parts`: the pieces that need no call, no server and no waiting.
func checkParts() {
    Task { @MainActor in
        checkCalls()
        checkHonest()
        checkCues()
        for kind in Trial.kinds { checkMatching(kind) }
        checkOneQuestion()
        checkReports()
        checkPanel()
        checkCaption()
        checkKept()
        await checkSound()
        exit(0)
    }
    RunLoop.main.run()
}

/// Lets the app draw and work for a moment.
@MainActor private func turn(_ seconds: Double) { RunLoop.main.run(until: Date() + seconds) }

/// What happens in a call, told second by second, and what the app has to do then. `+`: another app has the microphone at this second,
/// `-`: it has not, `~`: it has not but its sound goes on, `b`: it has not and a call is still being kept,
/// `q`: it has not and a question came lately, `a`: the same, and its sound goes on.
private func checkCalls() {
    func run(_ story: String) -> String {
        var call = Call(), told: [String] = []
        for step in story.split(separator: " ") {
            switch step {
            case "choose": call.choose()
            case "begin": call.begin()
            case "refuse": call.refuse()
            case "stop": call.stop()
            case "break": call.breakOff()
            case "back": call.resume()
            case "fail": call.giveUp()
            default:
                let how = step.first!, now = Date(timeIntervalSince1970: Double(step.dropFirst())!)
                switch call.look(inUse: how == "+", plays: how == "~" || how == "a", isBusy: how == "b", wasAsked: how == "q" || how == "a", at: now)
                {
                case nil: break
                case .goesOn(let since): told.append("on\(Int(since.timeIntervalSince1970))")
                case .some(let effect): told.append("\(effect)")
                }
            }
        }
        let state = call.isHearing ? "hears" : call.isResuming ? "breaks" : "quiet"
        return (told + [call.isAsking ? state + "?" : state]).joined(separator: " ")
    }
    let rows = [
        // It asks
        ("+0 +2 +4", "quiet", "a moment of dictation asks nothing"),
        ("+0 +2 +4 +6 +8", "ask quiet?", "a call asks once"),
        ("+0 +6 -8", "ask withdraw quiet", "nobody answered and the call is over: the question goes"),
        ("choose -2 -4", "quiet?", "his own question stays without a call"),
        ("+0 +6 refuse +8 +20", "ask quiet", "not now: it does not ask again in this call"),
        ("+0 +6 refuse -8 +10 +16", "ask ask quiet?", "it asks in the next one"),
        ("fail +0 +6", "ask quiet?", "after a failure it may ask"),
        // It hears
        ("+0 +6 begin +8", "ask on0 hears", "chosen: the call is known from its beginning"),
        ("choose begin -2 -200 -400", "ended ended ended hears", "started without a call: it stays on"),
        ("choose begin -2 +4 +6 -8 -14", "ended on4 on4 ended hears", "started before the call: it is known when it comes"),
        ("+0 begin +2 choose refuse +4", "on0 on0 hears", "the wrong brief? It stays with this one"),
        ("+0 begin +2 choose begin +4", "on0 on0 hears", "another brief in the middle: the call goes on"),
        // It ends
        ("+0 begin +2 -4 +6", "on0 on0 hears", "headphones changed: the same call"),
        ("+0 begin +2 -4 -8", "on0 hears", "its end is believed after five seconds"),
        ("+0 begin +2 -4 -10 +12", "on0 ended stop quiet", "the next call is not heard with this brief"),
        ("+0 begin +2 -4 -10 +12 +18", "on0 ended stop ask quiet?", "and asks for its own"),
        ("+0 begin +2 ~4 ~10 +12", "on0 ended on12 hears", "only muted: the same meeting"),
        ("+0 begin +2 -4 -10 -100", "on0 ended ended hears", "after the call it hears on for a while"),
        ("+0 begin +2 -4 -10 -130", "on0 ended stop quiet", "and then no more"),
        ("+0 begin +2 -4 b10 b130", "on0 ended ended hears", "but not while something is still kept"),
        ("+0 begin +2 ~4 a10 a130", "on0 ended ended hears", "muted for long, and asked something: it hears on"),
        ("+0 begin +2 -4 -10 q130", "on0 ended stop quiet", "a video with questions after the call does not keep it awake"),
        // He stops, or it breaks
        ("+0 begin +2 stop +4 +20", "on0 quiet", "stopped by hand: the call that goes on does not ask"),
        ("+0 begin +2 stop -4 +6 +12", "on0 ask quiet?", "the next one does"),
        ("+0 begin +2 break +4 +20", "on0 breaks", "broken off: nothing is asked"),
        ("+0 begin +2 break -4 back +6", "on0 on0 hears", "and back: the same call"),
        ("back", "quiet", "stopped while it was broken off: it does not come back"),
    ]
    let wrong = rows.filter { run($0.0) != $0.1 }.map { "\($0.2): \($0.0) gives \(run($0.0)), not \($0.1)" }
    report(wrong.isEmpty, "a call, told in \(rows.count) ways \(wrong)")
}

/// A call is deleted by the name in its file, so only its own name counts.
private func checkKept() {
    let folder = Session.root.appendingPathComponent("2031-01-01-100000"), files = FileManager.default
    func write(_ name: String) {
        let session = Session(folder: name, started: Date(), ended: Date(), interview: "x", audio: false)
        try! Session.encoder.encode(session).write(to: folder.appendingPathComponent("meta.json"))
    }
    try! files.createDirectory(at: folder, withIntermediateDirectories: true)
    write("../elsewhere")
    let strange = Session.all().count
    write(folder.lastPathComponent)
    report(strange == 0 && Session.all().count == 1, "a kept call that names another folder is not shown")
    try! files.removeItem(at: folder)
}

/// What the AI may not say: a number nobody gave.
private func checkHonest() {
    let all = ["34"]
    let bridge = "BRIDGE: I would guess 40 percent. What I did was the **price list**."
    report(
        Prompt.clean("The \"why\" refers to the last answer. BRIDGE: One hub is **too small**.") == "BRIDGE: One hub is **too small**.",
        "a thought before the answer is not shown")
    report(Prompt.honest(bridge, Set(all)) == "BRIDGE: What I did was the **price list**.", "a bridge stays marked when a sentence goes")
    report(Prompt.honest("BRIDGE: About 40 percent.", Set(all)) == "#unknown", "nothing left is no answer")
    report(Prompt.honest("I lead 34 people. We saved 70 hours.", Set(all)) == "I lead 34 people.", "a number nobody gave is not shown")
}

/// An answer becomes a few cues, and a cue goes quiet only when he has really said it.
private func checkCues() {
    let answer = [
        "At Naranja Freight I run the night shift of the Valencia hub, with 34 people.",
        "When I began, 18 percent of the trucks left late.",
        "I put up a handover board, so every team sees what the one before could not finish.",
        "After one year only 6 percent left late, and we haven't lost a carrier since.",
    ]
    let keys = ["34 people", "18 percent", "handover board", "6 percent", "lost a carrier"]
    let cues = CueCutter.cues(answer, keys)
    let text = answer.joined(separator: " ")
    report(cues.count == 5 && cues.map(\.line) == [0, 1, 2, 3, 3], "a cue for every key phrase, in order \(cues.map(\.text))")
    report(cues.allSatisfy { $0.text.count <= CueCutter.room + 8 && text.contains($0.text) }, "cues fit on a row and are his own words")
    report(cues.last?.text.contains("haven't") == true, "a cue never loses its “not”")
    report(
        CueCutter.cues(["We changed it. Then it worked."], []).count == 1 || !CueCutter.cues(answer, []).isEmpty,
        "an answer without key phrases has cues too")

    let ear = Ear(cues, in: answer)
    func covers(_ said: String, _ key: Int) -> Bool { ear.covered(said, from: { _ in 0 }).contains(cues[key].text) }
    let said = [
        ("so I lead thirty four people there at night", 0), ("there is a team of 34 persons", 0), ("eighteen percent of our trucks were late", 1),
        ("we made a hand over board for the teams", 2), ("now it's six percent", 3), ("and we did not lose any carrier", 4),
    ]
    let missed = said.filter { !covers($0.0, $0.1) }.map(\.0)
    report(missed.isEmpty, "said in his own words counts \(missed)")
    let other = [
        ("we are fourteen people in the office", 0), ("I like the board game evenings", 2), ("sixty percent of them", 3),
        ("it was a late evening", 1),
    ]
    let wrong = other.filter { covers($0.0, $0.1) }.map(\.0)
    report(wrong.isEmpty, "something else does not \(wrong)")
    report(
        ear.covered(String(repeating: "thousand ", count: 40) + "9223372036854775807 hundred").isEmpty,
        "a number without an end does not stop the app")
    let russian = ["Эта встреча очень важна для меня."]
    let abroad = Ear(CueCutter.cues(russian, ["встреча"]), in: russian)
    report(!abroad.covered("встреча").isEmpty && abroad.covered("встряска").isEmpty, "letters outside English are compared as they are")
    report(!"Why is that?".matches(Language.of("tr", nil, for: "en").back), "a language without its words yet points back to nothing")
}

/// Which reply belongs to which question, and which words of his to which card.
private func checkOneQuestion() {
    func same(_ a: String, _ b: String) -> Bool { Set(Follower.split(a)).means(Set(Follower.split(b))) }
    report(
        same("What did you do in Valencia", "And what did you do in Valencia?"), "a small word more: it is not asked again")
    report(
        !same("Which role interests you the", "Which role interests you the least?")
            && !same("How do you plan with the team", "How do you plan without the team")
            && !same("How well do you speak", "How well do you speak Dutch?"), "a word that turns the question or names its subject: it does not")
    var old = Follower(["I run the night shift of the Valencia hub."])
    _ = old.hear("I run the night shift of the", ended: false)
    var new = Follower(["I want to lead four hubs."], after: old)
    _ = new.hear("I run the night shift of the Valencia hub", ended: true)
    let rest = new.total, own = new.own("I want")
    _ = new.hear("I want", ended: true)
    report(
        rest == 2 && own == "I want" && new.total == 4, "the end of his last answer is hardly an answer to the next question [\(rest), \(new.total)]")
}

/// An invented meeting of one kind, in tests: its brief, and what the other side says.
struct Trial {
    let brief: Brief
    /// The tags that would be right, or "-", and what was said.
    let rows: [[String]]
    /// Those with an invented meeting in tests.
    static let kinds = Kind.all.map(\.name).filter { FileManager.default.fileExists(atPath: resource("../../../tests/" + $0).path) }
    init(_ kind: String) {
        let folder = resource("../../../tests/" + kind),
            text = try! String(contentsOf: folder.appendingPathComponent("questions.tsv"), encoding: .utf8)
        brief = Brief(folder.appendingPathComponent("brief"))
        rows = text.split(separator: "\n").map { $0.components(separatedBy: "\t") }
    }
}

/// The invented meetings, asked the way other sides ask. An unclear question costs a second, because the quick model
/// decides then. A wrong clear one shows the wrong answer.
private func checkMatching(_ kind: String) {
    let trial = Trial(kind), brief = trial.brief, rows = trial.rows
    let matcher = Matcher(brief.entries, brief.spoken), known = Set(brief.entries.map(\.id))
    let strange = rows.flatMap { $0[0].split(separator: "|").map(String.init) }.filter { $0 != "-" && !known.contains($0) }
    report(rows.count > 30 && strange.isEmpty, "\(kind): the questions fit the brief \(strange)")
    let found = rows.map { (row: $0, tag: matcher.clear($0[1])?.id) }.filter { $0.tag != nil }
    let wrong = found.filter { !$0.row[0].split(separator: "|").contains(Substring($0.tag!)) }.map { "\($0.tag!) for: \($0.row[1])" }
    report(wrong.isEmpty, "\(kind): no question brings up a wrong answer by its words alone \(wrong)")
    let least = ["Job interview": 5][kind] ?? 1  // what it was, so that it does not get worse
    report(found.count >= least, "\(kind): clear by its words alone: \(found.count) of \(rows.count) \(found.map { $0.tag! })")
    let own = brief.questions.flatMap { [$0.title] + $0.wordings }.filter { matcher.clear($0) == nil }
    report(own.count <= 6, "\(kind): a question asked as it is written down is found at once, but for \(own.count) \(own)")
}

private func checkReports() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    func event(_ second: Double, _ kind: Event.Kind, _ text: String, _ answer: String? = nil, _ points: [String]? = nil) -> Event {
        Event(at: start + second, kind: kind, text: text, answer: answer, points: points)
    }
    let words = { (count: Int) in Array(repeating: "word", count: count).joined(separator: " ") }
    let all = Answered.measure([
        event(10, .them, "Tell me about your team, please."),
        event(10.5, .shown, "Tell me about your team, please.", "team", ["34 people", "night shift"]),
        event(20, .me, "Um, I lead " + words(11)), event(30, .me, "you know, " + words(21)), event(31, .covered, "34 people"),
        event(40, .them, "And that was in Valencia, right?"), event(60, .them, "What went wrong once?"),
        event(61, .shown, "What went wrong once?", "AI", []),
    ])
    report(all.count == 2 && all[0].help == .prepared("team") && all[1].help == .ai, "two questions, and what helped with each")
    let one = all[0]
    report(one.start.map { abs($0 - 3.9) < 0.3 } ?? false, "it began after about 4 s [\(one.start ?? -1)]")
    report(one.pause.map { abs($0 - 0) < 0.6 } ?? false, "no pause where there was none [\(one.pause ?? -1)]")
    report(one.covered == ["34 people"], "what was covered")
    report(all[1].said.isEmpty && all[1].start == nil, "nothing heard: nothing is claimed")

    let reply =
        """
        Sure: {"questions": [{"n": 1, "good": "g", "improve": "i", "better": "I lead 34 people and saved **70** hours."},
        {"n": 9, "good": "x"}], "next": ["a", "", "b"]}
        """
    let read = try? Report.read(reply, all, facts: "thirty-four people")
    report(read?.notes.count == 1 && read?.next == ["a", "b"], "a report is read, a note for no question is left out")
    report(read?.notes.first?.unsure == ["70"], "a number nobody gave is marked \(read?.notes.first?.unsure ?? [])")
    report((try? Report.read("I could not do it.", all, facts: "")) == nil, "a reply that is no report is an error")
    let numbers = Numbers.all(in: "In twenty-six weeks, one hundred twenty of 1,200 parcels, one day, 6.5 percent, thirty four")
    report(numbers == ["26", "120", "1200", "65", "34"], "numbers in words are numbers \(numbers.sorted())")
    report(
        Numbers.all(in: "Vierunddreißig Personen, achtzehn Prozent, zweitausendsechsundzwanzig, fünfzigtausend", "de") == [
            "34", "18", "2026", "50000",
        ]
            && Numbers.all(in: "treinta y cuatro personas, dieciocho por ciento", "es") == ["34", "18"]
            && Numbers.all(in: "trentaquattro persone, diciotto parole", "it") == ["34", "18"], "in other languages too")
}

/// What is shown, what waits, and the way back. The AI is off.
@MainActor private func checkPanel() {
    _ = sample("Northquay")
    Briefs.shared.look()
    Store.chosen = "Northquay"
    let m = Model()
    m.aiOn = false
    m.reload()
    func ask(_ text: String) { m.offer(Card(question: text, entry: m.entries[0], options: m.entries)) }
    let notch = CGSize(width: 200, height: 32)
    let host = NSHostingView(rootView: Island(m: m, notch: notch))
    func size() -> CGSize {
        turn(0.05)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }
    let small = size().height
    m.ears.them.onLive?("So tell me")
    report(size().height == small && !m.talk.turns.isEmpty, "the first word is in the caption, and the notch stays as it is")

    ask("first")
    ask("second")
    report(m.card?.question == "first" && m.pending?.question == "second", "a new question waits while he has not answered")
    m.follow("I run the night shift of the Valencia hub", ended: true)
    report(m.answered, "his words move the answer on")
    ask("third")
    report(m.card?.question == "third" && m.pending == nil, "after he began, a new question takes over")
    m.back()
    report(m.card?.question == "first" && m.pending?.question == "third", "back: the one before, and this one waits [\(m.card?.question ?? "-")]")
    m.forward()
    report(m.card?.question == "third", "and forward again")
    m.close()
    report(m.card == nil && !m.history.isEmpty, "closed, but not lost")
    report(
        ScriptText.view(0, of: 9) == 0..<5 && ScriptText.view(5, of: 9) == 3..<8 && ScriptText.view(8, of: 9) == 4..<9
            && ScriptText.view(1, of: 3) == 0..<3, "five lines around the one he is on")

    // The arrows with ⌥
    m.settings.mode = .script
    m.show(Card(question: "Walk through it?", options: [], ai: "The **first** line. The **second** line. The **third** line."))
    let lines = [1, 1, 1, -1].map { step in
        m.move(step)
        return m.line
    }
    report(lines == [1, 2, 2, 1], "up and down go through the lines, and stay in the answer \(lines)")
    m.settings.mode = .points
    let points = [1, 1, -1].map { step in
        m.move(step)
        return m.cues.count(where: \.covered)
    }
    report(points == [1, 2, 1], "and through the points \(points)")
    m.settings.mode = .subtitles
    m.move(1)
    report(m.settings.mode != .subtitles, "down brings up the answer when only the translation is there")
    m.close()

    let long = Array(repeating: "This is one more sentence of an answer that is **far too long** to say in one go.", count: 9).joined(separator: " ")
    var tooLarge: [String] = []
    for scale in [0.8, 1, 1.6] {
        for mode in Mode.allCases {
            (m.settings.scale, m.settings.mode) = (scale, mode)
            m.show(Card(question: "A long one?", options: m.entries, ai: long))
            let now = size()
            if now.width > Island.width(scale, notch) + 1 || now.height > Island.tall * scale + 1 { tooLarge.append("\(mode) \(scale): \(now)") }
        }
    }
    report(tooLarge.isEmpty, "the longest answer stays inside the window at every size \(tooLarge)")
    m.settings.reset()
}

/// Where the caption is, and how it grows.
@MainActor private func checkCaption() {
    let talk = Talk()
    talk.hear("Good morning, can you hear me?", mine: true, ended: true)
    let before = talk.hasLines
    talk.hear("Yes, I can hear you well.", mine: false, ended: true)
    report(!before && talk.hasLines, "no empty box before the other side has said something")
    let free = CGRect(x: 0, y: 80, width: 1500, height: 860), size = Side.bottom.usual
    let places = Side.allCases.map { $0.frame($0.usual, in: free) }
    report(
        places.allSatisfy { free.contains($0) } && places[1].midX == 750 && places[1].minY > free.minY + 90 && places[0].midY == free.midY
            && !places[0].intersects(places[1]) && !places[1].intersects(places[2]), "left, right and at the bottom, above the buttons of the call")
    report([10, 700, 1400].map { Side.nearest($0, in: free) } == [.left, .bottom, .right], "he lets go of it: the nearest place")
    let way = CGSize(width: 50, height: 20)
    report(
        Side.bottom.pulled(size, by: way, .topRight) == CGSize(width: size.width + 100, height: size.height + 20)
            && Side.right.pulled(Side.right.usual, by: CGSize(width: -50, height: -20), .bottomLeft) == CGSize(width: 340, height: 272)
            && Side.left.pulled(size, by: CGSize(width: -9000, height: 0), .topRight).width == Side.left.least.width,
        "a pulled corner makes it larger, and never too small")
    let settings = Settings(UserDefaults(suiteName: "app.suflor.parts")!)
    (settings.side, settings.captionSize) = (.right, CGSize(width: 400, height: 300))
    settings.enlarge(9)
    (settings.showsCaption, settings.asksAI) = (false, false)
    let kept = Settings(UserDefaults(suiteName: "app.suflor.parts")!)
    report(
        !kept.showsCaption && !kept.asksAI && kept.side == .right && kept.captionSize.width == 400,
        "hidden stays hidden and off stays off, and it comes back where it was")
    let again = Settings(UserDefaults(suiteName: "app.suflor.none")!)
    report(
        settings.captionSize.width == 400 && settings.size(.bottom) == Side.bottom.usual && settings.letters == 1.8 && again.side == .bottom
            && again.letters == 1, "every place has a size of its own, and it begins at the bottom")
    settings.reset()
    UserDefaults().removePersistentDomain(forName: "app.suflor.parts")
}

/// Eight seconds of sound with a hole in it: the file is as long as the call and the hole is where it was.
@MainActor private func checkSound() async {
    let file = Store.home.appendingPathComponent("them.m4a"), start = Date(timeIntervalSince1970: 1_000_000)
    try? FileManager.default.removeItem(at: file)
    var failed = false
    let track = AudioTrack(file, started: start) { failed = true }
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    for tenth in 0..<80 where !(30..<50).contains(tenth) {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        buffer.frameLength = 4800
        for k in 0..<4800 { buffer.floatChannelData![0][k] = 0.3 * sinf(Float(tenth * 4800 + k) * 0.05) }
        track.add(buffer, at: start + Double(tenth) / 10)
    }
    await withCheckedContinuation { done in track.close(at: start + 9) { done.resume() } }
    guard !failed, let read = try? AVAudioFile(forReading: file),
        let all = AVAudioPCMBuffer(pcmFormat: read.processingFormat, frameCapacity: 400_000),
        (try? read.read(into: all)) != nil
    else { return report(false, "the sound of a call can be read") }
    let rate = read.processingFormat.sampleRate
    func loud(_ second: Double) -> Bool {
        let from = Int(second * rate)
        return (from..<from + 2000).contains { abs(all.floatChannelData![0][$0]) > 0.05 }
    }
    report(abs(Double(all.frameLength) / rate - 9) < 0.2, "the sound file is as long as the call [\(Double(all.frameLength) / rate) s]")
    report(loud(1) && loud(2.7) && !loud(3.4) && !loud(4.6) && loud(5.4) && loud(7) && !loud(8.5), "a hole in the sound stays where it was")
}

/// `--speed`: what a word costs. One hundred words of the other side over an answer on screen, drawn but not shown.
func measureSpeed() {
    Task { @MainActor in
        _ = sample("Northquay")
        Briefs.shared.look()
        Store.chosen = "Northquay"
        let m = Model()
        m.aiOn = false
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        for _ in 1...5 { m.reload() }
        print("a saved brief: read again in \((clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 5_000_000) ms")
        for mode in [Mode.script, .points] {
            m.settings.mode = mode
            m.show(Card(question: "Can you introduce yourself?", entry: m.entries[0], options: m.entries))
            let host = NSHostingView(rootView: Island(m: m, notch: CGSize(width: 200, height: 32)))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 688, height: 660), styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            turn(0.5)
            let words = (1...100).map { "word\($0)" }
            Island.drawn = 0
            let before = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for count in 1...100 {
                m.ears.them.onLive?(words.prefix(count).joined(separator: " "))
                turn(0.005)
                host.layoutSubtreeIfNeeded()
            }
            let spent = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - before) / 1e8
            print("\(mode): the panel was drawn \(Island.drawn) times for 100 words, \(String(format: "%.2f", spent)) ms of the main thread for each")
            m.talk.clear()
        }
        exit(0)
    }
    RunLoop.main.run()
}
