import Combine
import AppKit

/// What is on the panel, and what makes it change. Hearing is in Ears, the state of the call in Call, the AI in Helpers, the chat in Talk;
/// what happens with the words is in Questions, Answering, Screen and Subtitles.
@Observable final class Model {
    // MARK: The brief

    /// The answers there are. The matcher knows the open questions too.
    private(set) var entries: [Entry]
    private(set) var matcher: Matcher

    // MARK: The AI

    private(set) var helpers: Helpers
    var aiOn: Bool {
        get { settings.asksAI }
        set { settings.asksAI = newValue }
    }
    /// How much of the sentence that is still being said has been translated.
    var drafted = (id: "", count: 0)
    /// Goes up with every new question. A reply to an older one is ignored.
    var ticket = 0

    // MARK: Listening

    let ears = Ears()
    /// Listening, a call, a question which brief: see Call.
    var call = Call()
    var running: Bool { call.isHearing }
    var choosing: Bool { call.isAsking }
    var talking = false  // the user is speaking
    var hotkeys = true
    /// Of questions and remarks. The chat has its own.
    var translations: [String: String] = [:]
    /// What each question asks for, in a few words of his language.
    var points: [String: [String]] = [:]
    /// Being worked on, so nothing is asked twice.
    var explaining = Set<String>()
    /// Something to say to a remark that was no question.
    var turn = Turn()

    // MARK: The conversation so far

    /// The last 600 things. Redraws only a panel that shows the history.
    var timeline: [Event] = []
    /// Whoever keeps the call listens here.
    var onHappened: ((Event) -> Void)?
    let recorder = Recorder()

    // MARK: The screen

    var card: Card? { didSet { updateCues(from: oldValue) } }
    var pending: Card?
    /// The list of meetings, and what is unfolded in it.
    var listOpen = false { didSet { if listOpen != oldValue { listOpen ? shelf.open() : shelf.close() } } }
    let shelf = Shelf()
    var listIndex = 0
    var hidden = false
    /// The conversation so far.
    let talk = Talk()
    var error = ""
    var history: [Card] = []  // answers before this one
    var later: [Card] = []  // answers he went back from, behind `pending`
    var lastContext = ""
    var clicked = Date.distantPast

    // MARK: His answer

    /// The cues of the card on screen.
    var cues: [Cue] = []
    var ear = Ear()
    var line = 0
    var saidWords = 0  // of the current line
    var answerStarted: Date?
    var isLong = false
    var tip = ""
    let settings = Settings.shared
    var follower = Follower([])
    var myAnswer = ""
    var remindedFor: UUID?
    var tipAt = Date.distantPast
    /// He has begun with the answer on screen.
    var answered: Bool { follower.total >= 2 }

    private var clock: Timer?
    private var links: [Any] = []

    init() {
        let all = Current.now.brief?.entries ?? [], facts = Current.now.brief?.knowledge ?? ""
        entries = all.filter { !$0.isOpen }
        matcher = Matcher(all)
        helpers = Helpers(all, facts: facts)
        connect()
        recorder.watch(self)
        whenever {
            [Settings.shared.translates, Settings.shared.reminds]
        } changes: { [weak self] _ in
            guard let self else { return }
            if !self.settings.reminds { self.tip = "" }
            if self.aiOn, self.running { self.helpers.start(self.settings) }
        }
        whenever {
            API.Sources.shared.ready
        } changes: { [weak self] _ in
            guard let self, self.running, self.aiOn else { return }
            self.helpers.stop()
            self.helpers.start(self.settings)
        }
        // What his agent saves counts at once, also in the middle of a call.
        links.append(
            Briefs.shared.changed.receive(on: DispatchQueue.main).sink { [weak self] in
                // Caught while his agent is still writing the file: what is known stays until it is whole.
                if self?.running == true, let new = Briefs.shared[Store.chosen], new.answered == 0 || new.facts["meeting language"] == nil { return }
                self?.reload()
            })
        // A key works from the moment it is there.
        links.append(
            Keys.changed.receive(on: DispatchQueue.main).sink { [weak self] in
                guard let self else { return }
                self.helpers.stop()
                if self.aiOn, self.running { self.helpers.start(self.settings) }
                self.ears.restart()
            })
        clock = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.beat()
            self?.recorder.look()
        }
    }

    /// Another brief or changed answers: everything that was made from them is made again, in place. Listening goes on, and so does the
    /// answer on screen, unless it is another brief or another language.
    func reload() {
        let old = (name: Current.now.brief?.name, language: language.code, names: names, spoken: language.cues)
        Current.now = Current(Briefs.shared[Store.chosen])
        helpers.stop()
        let all = Current.now.brief?.entries ?? [], facts = Current.now.brief?.knowledge ?? ""
        entries = all.filter { !$0.isOpen }
        matcher = Matcher(all)
        helpers = Helpers(all, facts: facts)
        ticket += 1
        listIndex = 0
        if old.name != Current.now.brief?.name || old.language != language.code {
            (card, pending, later, history) = (nil, nil, [], [])
            (translations, points) = ([:], [:])
        }
        if running {
            if aiOn { helpers.start(settings) }
            askAgain()
            // The ears listen for other names, perhaps in another language.
            if old.language != language.code || old.names != names { ears.restart() }
        }
        let code = language.code
        if old.spoken.isEmpty || code != old.language { Task { @MainActor in if await Words.fetch(code), language.code == code { self.reload() } } }
    }
    /// Another meeting: nothing of the one before may be shown, or sent along with a question.
    func forget() {
        (card, pending, later, history) = (nil, nil, [], [])
        (translations, points, timeline) = ([:], [:], [])
        talk.clear()
        drafted = ("", 0)
        stopContext()
    }
    private func connect() {
        ears.onSound = { [weak self] side, buffer, at in self?.recorder.hear(side, buffer, at: at) }
        ears.tell = { [weak self] in self?.learn($0) }
        // An empty text is left to beat(), so the panel does not grow and shrink with every sentence.
        ears.them.onLive = { [weak self] text in
            guard let self, !text.isEmpty else { return }
            self.talk.hear(text, mine: false, ended: false)
        }
        ears.them.onLate = { [weak self] text in
            self?.talk.correct(tidy(text), mine: false)
            self?.correct(text)
        }
        ears.me.onLate = { [weak self] text in self?.talk.correct(text, mine: true) }
        talk.onPiece = { [weak self] piece in self?.translatePiece(piece) }
        talk.onGrowing = { [weak self] in self?.translateGrowing() }
        ears.them.onPeek = { [weak self] text in self?.peek(text) }
        ears.them.onUtterance = { [weak self] text, ended in self?.handle(text, ended: ended) }
        ears.me.onLive = { [weak self] text in self?.follow(text, ended: false) }
        ears.me.onUtterance = { [weak self] text, _ in self?.follow(text, ended: true) }
    }

    /// Goes away by itself. A problem is written to `error` directly and stays.
    func notice(_ text: String) {
        error = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in if self?.error == text { self?.error = "" } }
    }

    // MARK: Start and stop

    private static var away: String { tr("No connection. What is being said is written as soon as it is back.") }

    func toggle() {
        if running || call.isResuming { return stop() }
        choose()
    }
    /// Also in the middle of a call, when it was the wrong one.
    func choose() {
        call.choose()
        (listOpen, hidden) = (false, false)
    }
    /// He has chosen. An empty name: without a brief.
    func begin(with name: String) {
        Store.chosen = name
        if running {  // the wrong one was chosen before: what was said stays, what was made of it does not
            call.begin()
            listOpen = false
            stopContext()
            reload()
            return recorder.changed()
        }
        forget()
        reload()
        guard CloudEar.hasKey else {
            call.refuse()
            listOpen = true  // it says there what is missing
            return error = tr("Enter a key first: Settings, Connections.")
        }
        API.Sources.shared.look()
        call.begin()
        (listOpen, shelf.over) = (false, nil)
        start()
    }
    func decline() {
        call.refuse()
        if !running { notice(tr("Not listening. Click the notch to start.")) }
    }

    func start() {
        error = ""
        happened(.note, "Listening started")
        if aiOn { helpers.start(settings) }
        ears.start()
    }
    private func learn(_ news: Ears.News) {
        switch news {
        case .open: preflight()
        case .broke: breakOff()
        case .back:
            call.resume()
            if aiOn { helpers.start(settings) }  // a new key or a new brief may have come in between
        case .fine: error = ""
        case .trouble(let text): error = text
        case .gaveUp(let text):
            fallSilent()
            error = text
        case .line(let open): if !open { error = Self.away } else if error == Self.away { error = "" }
        }
    }

    /// He stops it.
    func stop() {
        end()
        call.stop()
    }
    /// The call is over, or it does not work.
    func fallSilent() {
        end()
        helpers.stop()
        call.giveUp()
    }
    /// It starts by itself in a moment, so a call that is being kept stays open.
    private func breakOff() {
        end(again: true)
        call.breakOff()
    }
    private func end(again: Bool = false) {
        for turn in talk.closeAll() { happened(turn.kind == .me ? .me : .them, turn.text) }
        if running { happened(.note, again ? "Listening broke off" : "Listening stopped") }
        if !again {
            learnFromCall()
            endRecording()
        }
        ears.stop()
    }

    /// What was really asked, for his agent. Known now, also when the call is not kept.
    private func learnFromCall() {
        guard running, let brief = Current.now.brief.flatMap({ Briefs.shared[$0.name] }) else { return }
        let questions = Answered.measure(timeline, asking: language.cues)
        shelf.over = Briefs.shared.lesson(brief, questions.map { ($0, $0.prepared(in: brief.entries)) }).map { (brief.name, $0) }
    }

    func quit() {
        stop()
        helpers.stop()
        NSApp.terminate(nil)
    }

    /// One line at the start that says what works.
    private func preflight(last: Bool = false) {
        ears.after(6) { [weak self] in
            guard let self else { return }
            let ai = self.helpers.answers.ready
            if self.aiOn, !ai, !last { return self.preflight(last: true) }  // give the AI six more seconds
            let mark = { (ok: Bool) in ok ? "✓" : "✗" }
            let report = [
                self.ears.heard ? tr("Sound ✓") : tr("Sound: nothing heard yet"),
                tr("Microphone \(mark(self.ears.micOn))"),
                !CloudEar.hasKey ? tr("Text ✗: no key") : tr("Text \(mark(self.ears.them.cloud.open))"),
                "AI \(self.aiOn ? mark(ai) : tr("off"))",
                tr("Shortcuts \(mark(self.hotkeys))"),
            ].joined(separator: "  ")
            if report.contains("✗") { self.error = report } else { self.notice(report) }
            log("preflight \(report)")
            self.expectSound()
        }
    }
    /// macOS says nothing when it withholds the sound: there is only silence.
    private func expectSound() {
        ears.after(20) { [weak self] in
            guard let self, !self.ears.heard, self.recorder.inCall() else { return }
            self.error = tr("No sound from the call. Allow it: System Settings, Privacy & Security, Screen & System Audio Recording.")
        }
    }

    func toggleAI() {
        aiOn.toggle()
        guard !aiOn else { return running ? helpers.start(settings) : () }
        ticket += 1
        helpers.stop()
    }
}
