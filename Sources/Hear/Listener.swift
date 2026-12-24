import AVFoundation

/// Turns the words of the service into utterances: what is being said, when it is over, and what was heard while the connection was away.
final class Listener {
    var onLive: ((String) -> Void)?  // text so far in this utterance
    var onLate: ((String) -> Void)?  // the whole last utterance again, when its final text came after it was handed over
    var onUtterance: ((String, Date) -> Void)?  // finished utterance, time the voice stopped
    var onLevel: ((Float) -> Void)?
    var onPeek: ((String) -> Void)?  // short silence, the question may be over
    let cloud = CloudEar()
    var lastVoice = Date.distantPast
    static let pause = 0.6  // seconds of silence that end a question

    private var finalText = "", volatileText = ""
    private var peeked = "", handed = ""
    private var lastChange = Date.distantPast, closing = false, closingSince = Date.distantPast, closes = 0
    /// Final texts asked for and not here yet, and when the last one was asked for.
    private var awaited = 0, askedAt = Date.distantPast
    /// The connection broke during this utterance. Its sound is sent again, so nothing is handed over before that was written.
    private var isBehind = false
    /// Seconds of voice since the service last wrote something, and how many it may miss before it counts as frozen.
    private var unheard = 0.0, patience = Listener.usualPatience
    private static let usualPatience = 1.8
    private var floor: Float = 0.001, timer: Timer?

    func start(vocabulary: [String]) {
        cloud.onText = { [weak self] text, isFinal in self?.result(text, isFinal) }
        cloud.onBreak = { [weak self] in self?.broken() }
        cloud.start(vocabulary: vocabulary)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        cloud.stop()
        reset()
        closing = false
        closingSince = .distantPast
        (awaited, patience) = (0, Self.usualPatience)
    }
    private func reset() {
        (finalText, volatileText, isBehind, unheard) = ("", "", false, 0)
    }

    /// From the audio thread.
    func feed(_ b: AVAudioPCMBuffer) {
        guard b.frameLength > 0, b.format.sampleRate > 0 else { return }
        cloud.feed(b)
        guard let p = b.floatChannelData?[0] else { return }
        var s: Float = 0
        for i in 0..<Int(b.frameLength) { s += p[i * b.stride] * p[i * b.stride] }
        let rms = (s / Float(b.frameLength)).squareRoot(), seconds = Double(b.frameLength) / b.format.sampleRate
        DispatchQueue.main.async { [self] in
            // Later: energy gate with a slowly tracked noise floor; a real voice detector if noisy calls misfire
            floor = rms < floor ? rms : min(floor * 1.002 + 1e-7, 0.01)
            if rms > max(0.004, floor * 4) {
                lastVoice = Date()
                unheard += seconds
            }
            onLevel?(rms)
        }
    }

    private func broken() {
        awaited = 0
        defer { closingSince = .distantPast }  // that final text will not come any more
        // Over, and all of it was heard but perhaps the last word: handed over as it is, which is faster than hearing it again.
        if closing, !isBehind, !text.isEmpty { return }
        guard !text.isEmpty || unheard > 0.3 || isBehind else { return }
        (isBehind, closing) = (true, false)
        (finalText, volatileText) = ("", "")  // the new connection writes the whole utterance
    }

    private func result(_ s: String, _ isFinal: Bool) {
        unheard = 0
        if isFinal { awaited = max(0, awaited - 1) }
        if !isBehind { patience = Self.usualPatience }
        if closingSince.ago < 5 {
            // Everything up to the final text we asked for belongs to the utterance that was already handed over.
            // A guess that was heard again may be shorter than the one before: the end of a question must not get lost in it.
            if closing, isFinal || s.wordCount >= volatileText.wordCount { volatileText = isFinal ? "" : s }
            if closing, isFinal, !s.isEmpty { finalText += (finalText.isEmpty ? "" : " ") + s }
            if !closing, isFinal, !s.isEmpty { onLate?((handed.isEmpty ? "" : handed + " ") + s) }
            if isFinal, awaited == 0 { closingSince = .distantPast }
            return
        }
        if isFinal {
            if !s.isEmpty { finalText += (finalText.isEmpty ? "" : " ") + s }
            volatileText = ""
        } else {
            volatileText = s
        }
        lastChange = Date()
        onLive?(text)
    }

    /// The recognizer often emits stray bits such as ", you.." in the silence between questions.
    private var text: String {
        let raw = (finalText + (volatileText.isEmpty ? "" : " " + volatileText)).replacingOccurrences(of: "  ", with: " ")
        return tidy(raw.trimmingCharacters(in: .whitespacesAndNewlines)).replacingOccurrences(
            of: language.strays, with: "", options: .regularExpression)
    }

    private func tick() {
        let quiet = lastVoice.ago
        guard cloud.open else {
            // However long it takes: the sound is kept, and nothing is over before it was written.
            if unheard > 0.3 { isBehind = true }
            return
        }
        // Open, but it writes nothing although somebody speaks: a new connection gets the sound again. That one has to be given time too.
        if !closing, text.isEmpty || !isBehind, cloud.openedAt.ago > patience, unheard > patience || text.isEmpty && unheard > 0.8 && quiet > 1.5 {
            let isNoise = patience > 8  // music or a fan: it was tried twice
            patience = min(40, patience * 2)
            unheard = isNoise ? 0 : unheard
            if !isNoise { cloud.renew(same: patience <= Self.usualPatience * 2) }
        }
        if text.isEmpty, !isBehind {
            if quiet > 3 { unheard = 0 }
            if unheard == 0, !closing { cloud.keep(seconds: 1) }
            return
        }
        guard !closing else { return }
        if !isBehind, quiet > 0.2, text != peeked {
            peeked = text
            onPeek?(text)
        }
        // Asked for now, the final text is there about 0.3 s sooner, and no worse (measured, 41 questions). Not at every breath: that would be.
        if !isBehind, quiet > 0.2, !volatileText.isEmpty, lastVoice > askedAt, askedAt.ago > 1.5 { ask() }
        // Silence, or something else is making a noise.
        let isOver = quiet > Self.pause || !text.isEmpty && lastChange.ago > 2.2
        guard isOver else { return }
        close()
    }

    private func ask() {
        awaited += 1
        askedAt = Date()
        cloud.finish()
    }

    private func close() {
        closing = true
        closes += 1
        let ended = lastVoice, wasBehind = isBehind, mine = closes
        if wasBehind || !volatileText.isEmpty {
            closingSince = Date()
            if awaited == 0 || lastVoice > askedAt { ask() }
        }
        Task { @MainActor in
            let start = Date()
            // The final text is clearly better than the last guess and takes a little longer. After a break it is all there is.
            while closingSince != .distantPast, start.ago < (wasBehind ? 4 : 0.4) { try? await Task.sleep(for: .milliseconds(20)) }
            guard closing, mine == closes else { return }  // it broke meanwhile: the utterance goes on with the next connection
            let said = text
            if said.isEmpty, wasBehind, closingSince != .distantPast, patience < 8 {
                // Asked for the final text and got no answer at all: once more with a new connection.
                (closing, patience) = (false, patience * 2)
                return cloud.renew()
            }
            handed = finalText
            awaited = 0
            reset()
            closing = false
            cloud.keep(seconds: 0)
            if !said.isEmpty { onUtterance?(said, ended) }
        }
    }
}
