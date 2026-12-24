import AVFoundation

/// Both sides of a call: the sound of the Mac with a listener for the other side, the microphone with one for him. Opens them, opens them
/// again when something breaks, and tells what happened. What the words mean, and what is on screen, is not its business.
@Observable final class Ears {
    enum News {
        case open  // both sides, for the first time
        case broke, back  // it starts again by itself in a moment, and it has
        case gaveUp(String)
        case trouble(String), fine
        case line(open: Bool)  // to whoever writes the words down
    }
    let them = Listener(), me = Listener()
    let loudness = Loudness()
    /// Any sound from the other side yet.
    var heard = false
    private(set) var soundOn = false
    var micOn = false
    @ObservationIgnored var tell: (News) -> Void = { _ in }
    /// Every buffer of both sides, on the audio threads.
    @ObservationIgnored var onSound: (Event.Kind, AVAudioPCMBuffer, Date) -> Void = { _, _, _ in }

    private let sound = SystemAudio(), mic = Microphone()
    /// Without headphones the call would echo into the microphone, so it is skipped while the other side is talking.
    @ObservationIgnored private var echoes = true
    /// Goes up with every start and stop: whatever was meant for the one before does nothing.
    private var run = 0
    private var tries = 0
    private var isOn = false
    private var opening: Task<Void, Never>?

    init() {
        sound.onBuffer = { [weak self] buffer, at in
            self?.them.feed(buffer)
            self?.onSound(.them, buffer, at)
        }
        mic.onBuffer = { [weak self] buffer, at in
            self?.onSound(.me, buffer, at)
            guard let self, !self.echoes || self.them.lastVoice.ago > 0.25 else { return }
            self.me.feed(buffer)
        }
        them.cloud.onOpen = { [weak self] open in if self?.isOn == true { self?.tell(.line(open: open)) } }
        them.onLevel = { [weak self] level in
            guard let self else { return }
            if level > 0.004, !self.heard { self.heard = true }
            self.show(level, fading: 0.85, on: \.them)
        }
        me.onLevel = { [weak self] level in self?.show(level, fading: 0.8, on: \.me) }
    }
    private func show(_ level: Float, fading: Float, on side: ReferenceWritableKeyPath<Loudness, Float>) {
        let new = max(level, loudness[keyPath: side] * fading)
        if abs(new - loudness[keyPath: side]) > 0.002 { loudness[keyPath: side] = new }
    }

    // MARK: Start and stop

    func start() {
        tries = 0
        open(again: false)
    }
    func stop() {
        run += 1
        close()
    }

    private func open(again: Bool) {
        run += 1
        (isOn, heard) = (true, false)
        let mine = run, previous = opening
        opening = Task { @MainActor in
            await previous?.value  // one at a time
            guard mine == run else { return }
            isOn = true  // the one before may have closed just now
            do {
                them.start(vocabulary: names)
                if !isCheck {  // the checks never open the microphone or the sound of the Mac
                    try sound.start()
                    soundOn = true
                    tell(again ? .fine : .open)
                    await openMicrophone(mine)
                }
                log("listening")
                if mine == run { tries = 0 } else { close() }  // stopped while starting
            } catch {
                log("start: \(error)")
                guard mine == run else { return close() }
                let text = tr("Sound could not be opened: \(error.localizedDescription)")
                tries += 1
                if tries < 6 { startAgain(in: 2) } else { return tell(.gaveUp(text)) }
                tell(.trouble(text))
            }
        }
    }
    @MainActor private func openMicrophone(_ mine: Int) async {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            log("mic denied")
            return tell(.trouble(tr("The microphone is not allowed: System Settings, Privacy & Security, Microphone.")))
        }
        guard mine == run else { return }
        do {
            echoes = playsThroughSpeakers()
            try mic.start()
            me.start(vocabulary: names)
            micOn = true
        } catch {
            log("mic: \(error)")
            after(2) { [weak self] in Task { @MainActor in await self?.openMicrophone(mine) } }
        }
    }
    private func close() {
        isOn = false  // first: a line that is closed on purpose is no lost connection
        sound.stop()
        them.stop()
        mic.stop()
        me.stop()
        (soundOn, micOn) = (false, false)
        loudness.me = 0
    }

    // MARK: When something goes wrong

    /// Unless it has been stopped or started again by then.
    func after(_ seconds: Double, _ work: @escaping () -> Void) {
        let mine = run
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in if self?.run == mine { work() } }
    }
    private func startAgain(in seconds: Double) {
        tell(.broke)
        stop()
        after(seconds) { [weak self] in
            self?.tell(.back)
            self?.open(again: true)
        }
    }

    /// Other names to listen for, another language, another key.
    func restart() { if isOn { startAgain(in: 0.3) } }

    /// After sleep.
    func recover() {
        guard isOn else { return }
        log("recover")
        tries += 1
        if tries < 6 { startAgain(in: 1) } else { tell(.gaveUp(tr("Listening stopped. Click the notch and press start."))) }
    }

    /// Headphones changed.
    func changeOutput() {
        guard isOn, !isCheck else { return }
        echoes = playsThroughSpeakers()
        do {
            try sound.start()
            tell(.fine)
        } catch {
            tell(.trouble(tr("The sound output changed: \(error.localizedDescription)")))
            after(1) { [weak self] in self?.changeOutput() }
        }
    }

    /// macOS asks once for each. Better before the first call than in it.
    @MainActor func askPermissions() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        guard !isOn else { return }
        let once = SystemAudio()
        do { try once.start() } catch { log("permission: \(error)") }
        try? await Task.sleep(for: .seconds(1))
        once.stop()
    }
}
