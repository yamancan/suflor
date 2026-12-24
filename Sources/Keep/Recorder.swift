import AVFoundation
import AppKit
import SwiftUI

// Keeping a call: what was said, what was on screen and, when he wants it, the sound of both sides.
// Everything is written on queues of its own. A full disk ends the recording, never the listening or an answer.

// MARK: - The session

/// Keeps the words of every call by itself, and the sound too while `settings.recording` is on.
/// A call is when another app has had the microphone for a while: what was said since then is kept, and it ends with the call,
/// so what he watches or says before and after it is not.
@Observable final class Recorder {
    /// Being written now.
    private(set) var session: Session?
    /// Looked up every two seconds, and by the checks in their own way.
    var inCall: () -> Bool = otherAppUsesMicrophone
    var stillPlays: () -> Bool = callerStillPlays
    private var lastLook = Date.distantPast
    /// This session has seen its call.
    private var wasInCall = false
    /// A few seconds of dictation are no call.
    var callAfter = 20.0
    /// He chose another brief in the middle of the call.
    func changed() {
        guard var now = session else { return }
        now.interview = Current.now.brief?.name ?? tr("Without a brief")
        session = now
        do {
            try now.save()
            try Session.Used(Current.now)?.save(to: now)
        } catch { broke(error) }
    }
    /// What went into the file, for the text to read.
    private var kept: [Event] = []

    private weak var m: Model?
    private var links: [Any] = []
    private let queue = DispatchQueue(label: "record.words", qos: .utility), finishing = DispatchGroup()
    private var file: FileHandle?
    private let lock = NSLock()
    // Read on the audio threads, behind the lock.
    @ObservationIgnored private var tracks: [Event.Kind: AudioTrack] = [:]
    @ObservationIgnored private var isHearing = false

    func watch(_ model: Model) {
        m = model
        model.onHappened = { [weak self] in self?.write($0) }
        whenever {
            model.settings.recording
        } changes: { [weak self] in
            self?.recordingChanged($0)
        }
        whenever {
            model.settings.mode
        } changes: { [weak model] in
            model?.happened(.note, "Appearance: \($0.name)")
        }
        let closing = [
            (NotificationCenter.default, NSApplication.willTerminateNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification),
        ]
        for (center, name) in closing {
            links.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    if let m = self?.m, m.running || m.call.isResuming { m.fallSilent() }  // it does not listen again by itself when the Mac wakes up
                    self?.m?.endRecording()
                    self?.finish()
                })
        }
    }

    /// Sound on or off. Switched on outside a call it keeps whatever is said from now on.
    private func recordingChanged(_ on: Bool) {
        if on, session == nil, m?.running == true { begin() }
        if on, session != nil { addTracks([.them, .me]) }
        lock.withLock { isHearing = on }  // off: the files stay open and get silence
    }

    private func lookForCall() {
        guard lastLook.ago > 2, let m else { return }
        lastLook = Date()
        let asked = m.timeline.last { $0.kind == .shown }?.at ?? .distantPast
        var call = m.call
        let effect = call.look(inUse: inCall(), plays: stillPlays(), isBusy: session != nil, wasAsked: asked.ago < Call.sleepsAfter, at: Date())
        // A stop is told while it still listens, so that its end is written down.
        if effect == .stop { m.fallSilent() }
        if call != m.call { m.call = call }
        switch effect {
        case .ask: (m.hidden, m.listOpen) = (false, false)
        case .goesOn(let since): if session != nil { wasInCall = true } else if hasWords(since) { begin() }
        case .ended:
            guard session != nil, wasInCall || !m.settings.recording else { return }
            m.endRecording()
            if wasInCall { m.notice(tr("The call is over and kept.")) }
        case .withdraw, .stop, nil: break
        }
    }
    /// A call that has lasted, and somebody has spoken in it.
    private func hasWords(_ since: Date) -> Bool {
        guard let m, m.settings.keepsCalls || m.settings.recording, since.ago > callAfter else { return false }
        return m.timeline.contains { $0.kind == .them && $0.at >= since }
    }

    private func begin() {
        guard let m, session == nil else { return }
        let now = Date(), callSince = m.call.since
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd-HHmmss"
        var folder = format.string(from: now)
        while FileManager.default.fileExists(atPath: Session.root.appendingPathComponent(folder).path) { folder += "-2" }
        let new = Session(
            folder: folder, started: min(now, callSince ?? now), ended: nil, interview: Current.now.brief?.name ?? tr("Without a brief"), audio: false
        )
        do {
            try FileManager.default.createDirectory(at: new.url, withIntermediateDirectories: true)
            try new.save()
            // As it is now: his agent may change the brief afterwards.
            try Session.Used(Current.now)?.save(to: new)
            let events = new.url.appendingPathComponent("events.jsonl")
            try Data().write(to: events)
            file = try FileHandle(forWritingTo: events)
        } catch {
            broke(error)
            return
        }
        Session.live = folder
        session = new
        wasInCall = false
        kept = []
        if m.settings.recording {  // switched on before the call began
            addTracks([.them, .me])
            lock.withLock { isHearing = true }
        }
        if let callSince { for event in m.timeline where event.at >= callSince { write(event) } }
        m.happened(.note, "Keeping started, appearance: \(m.settings.mode.name)")
    }

    private func addTracks(_ kinds: [Event.Kind]) {
        guard var now = session, !now.audio else { return }
        now.audio = true
        session = now
        let new = kinds.map { kind in
            let url = now.url.appendingPathComponent(kind.rawValue + ".m4a")
            return (kind, AudioTrack(url, started: now.started) { [weak self] in self?.soundBroke() })
        }
        lock.withLock { tracks = Dictionary(uniqueKeysWithValues: new) }
        queue.async { [weak self] in do { try now.save() } catch { self?.broke(error) } }
    }

    fileprivate func end() {
        m?.call.cut(at: Date())  // also when it could not even begin, or it would try again every two seconds
        guard var done = session else { return }
        leave()
        session = nil
        done.ended = Date()
        let (open, words) = (tracks.values, file)  // only this thread changes them
        lock.withLock {
            tracks = [:]
            isHearing = false
        }
        file = nil
        let all = DispatchGroup()
        for track in open {
            all.enter()
            track.close(at: done.ended!) { all.leave() }
        }
        finishing.enter()
        let transcript = m?.transcript(kept.sorted { $0.at < $1.at }, of: done)
        // `ended` is written last: until then the files are still being closed.
        all.notify(queue: queue) { [finishing] in
            try? words?.close()
            // Switched on and off at once: nothing is in it.
            if done.ended!.timeIntervalSince(done.started) < 1 {
                try? FileManager.default.removeItem(at: done.url)
            } else {
                try? done.save()
                try? transcript?.write(to: done.url.appendingPathComponent("conversation.md"), atomically: true, encoding: .utf8)
            }
            finishing.leave()
            DispatchQueue.main.async { if Session.live == done.folder { Session.live = nil } }
        }
    }

    /// Waits for the last bytes, when the app or the Mac is about to stop.
    func finish() { _ = finishing.wait(timeout: .now() + 3) }

    // MARK: What is written

    /// From the audio threads. `at`: when the first sample of the buffer was heard.
    func hear(_ kind: Event.Kind, _ buffer: AVAudioPCMBuffer, at: Date) {
        lock.withLock { isHearing ? tracks[kind] : nil }?.add(buffer, at: at)
    }

    private func write(_ event: Event) {
        guard session != nil, let file else { return }
        kept.append(event)
        queue.async { [weak self] in
            do {
                try file.write(contentsOf: Session.encoder.encode(event) + Data("\n".utf8))
                try file.synchronize()
            } catch { self?.broke(error) }
        }
    }

    // MARK: When it cannot write

    private func broke(_ error: Error) {
        log("record: \(error)")
        DispatchQueue.main.async { [weak m] in
            m?.endRecording()
            m?.notice(tr("Keeping stopped: the disk cannot be written."))
        }
    }

    private func soundBroke() {
        DispatchQueue.main.async { [weak self] in
            guard let self, session != nil else { return }
            lock.withLock { self.isHearing = false }
            m?.notice(tr("Sound recording stopped: the disk cannot be written. The text goes on."))
        }
    }

    // MARK: Which answers were really on screen

    private var onScreen: (key: String, since: Date, card: Card, points: [String])?
    private var noted = ""

    /// Ten times a second. An answer counts when it is final and up for a moment, or when he had two seconds to read it.
    /// A hidden panel and the words of an answer still being written do not.
    func look() {
        guard let m else { return }
        lookForCall()
        if m.card == nil { noted = "" }  // the same answer again after an empty screen counts again
        let isVisible = !m.hidden && !m.listOpen && m.settings.mode != .subtitles
        guard isVisible, let card = m.card, !card.body.isEmpty else {
            leave()
            return
        }
        let key = "\(card.id) \(card.entry?.id ?? "AI")"
        if onScreen?.key != key { leave() }
        if key == noted { return }
        onScreen = (key, onScreen?.since ?? Date(), card, m.cues.isEmpty ? card.keys : m.cues.map(\.text))
        if !card.thinking, onScreen!.since.ago > 0.7 { note() }
    }

    private func leave() {
        if let onScreen, onScreen.since.ago > 2 { note() }
        onScreen = nil
    }

    private func note() {
        guard let now = onScreen else { return }
        onScreen = nil
        noted = now.key
        m?.happened(.shown, now.card.question, answer: now.card.entry?.id ?? "AI", points: now.points, at: now.since)
    }
}

// MARK: - Its end, and the text of it

extension Model {
    /// Listening is over, and so is the call.
    func endRecording() {
        recorder.end()
        settings.recording = false
    }

    /// The conversation to read: both sides, the translation, and the answers that were on screen.
    func transcript(_ events: [Event], of session: Session) -> String {
        let lines = events.compactMap { event -> String? in
            switch event.kind {
            case .them:
                let translation = Talk.pieces(event.text, ended: true).done.compactMap(talk.translation(of:)).joined(separator: " ")
                return tr("**Other side:** \(event.text)") + (translation.isEmpty ? "" : "\n  _\(translation)_")
            case .me: return tr("**You:** \(event.text)")
            case .shown:
                let answer = event.answer == "AI" ? tr("written by AI") : entries.first { $0.id == event.answer }?.title ?? event.answer ?? ""
                return tr("> On screen: \(answer) (\((event.points ?? []).joined(separator: ", ")))")
            default: return nil
            }
        }
        return "# \(session.interview), \(session.started.formatted(date: .long, time: .shortened))\n\n" + lines.joined(separator: "\n\n") + "\n"
    }
}

/// What is being kept now. Nothing otherwise.
struct RecordingDot: View {
    private let recorder: Recorder, settings: Settings
    @Environment(\.panelScale) private var k
    init(m: Model) {
        recorder = m.recorder
        settings = m.settings
    }

    var body: some View {
        // A ring while the words are kept, a full red dot while the sound is.
        if recorder.session != nil {
            Image(systemName: settings.recording ? "record.circle.fill" : "record.circle").font(.system(size: 10 * k, weight: .semibold))
                .foregroundStyle(settings.recording ? .red : Ink.dim)
                .help(settings.recording ? tr("Text and sound are being kept") : tr("The text of the call is being kept"))
                .accessibilityLabel(settings.recording ? tr("Recording sound") : tr("Keeping text"))
        }
    }
}
