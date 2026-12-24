import SwiftUI
import AVFoundation

/// Speech to text at ElevenLabs, directly or through OpenRouter. Only the address differs. The first one there is a key for hears, and when its
/// connection breaks the other one goes on.
/// The sound of the utterance is kept until it is handed over: a new connection gets it again, so a break costs time and no words.
final class CloudEar {
    var onText: ((String, Bool) -> Void)?  // the utterance so far; true when it is finished
    var onBreak: (() -> Void)?  // the connection is gone, the next one starts the utterance anew
    var onOpen: ((Bool) -> Void)?
    private(set) var open = false {
        didSet {
            if open == oldValue { return }
            if open { openedAt = Date() }
            onOpen?(open)
        }
    }
    private(set) var openedAt = Date.distantPast
    var host: String?  // the checks have a server of their own
    /// Whose keys there are, the best first. OpenRouter's is an alpha (December 2026), so it comes last.
    private static func choices() -> [(Keys.Service, String)] {
        Keys.Service.allCases.map { ($0, Keys.get($0)) }.filter { !$0.1.isEmpty }
    }
    static var hasKey: Bool { !choices().isEmpty }
    /// Ephemeral: the shared session may write the request, and the key in it, to a file.
    static let web = URLSession(configuration: .ephemeral)
    private var socket: URLSessionWebSocketTask?, wanted = false, tries = 0
    /// The next connection goes to the same service.
    private var stays = false
    private let queue = DispatchQueue(label: "cloud ear")
    /// Only used on `queue`, like the next two: the sound comes from a thread of its own.
    private var line: URLSessionWebSocketTask?
    private var converter: AVAudioConverter?, waiting = Data()
    /// The sound of this utterance, as it came.
    private var kept: [AVAudioPCMBuffer] = []
    private static let most = 30.0
    private static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    /// The bytes of a tenth of a second; half of it was measured and is not faster.
    private static let chunk = 3200

    func start(vocabulary: [String]) {
        (wanted, tries) = (true, 0)
        DispatchQueue.global().async { [weak self] in
            let choices = Self.choices()  // the keychain may take its time
            DispatchQueue.main.async { if !choices.isEmpty { self?.connect(choices, vocabulary) } }
        }
    }

    func stop() {
        wanted = false
        open = false
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        queue.async { (self.line, self.kept) = (nil, []) }
    }
    /// Everything before the last seconds is over and done with.
    func keep(seconds: Double) { queue.async { self.trim(seconds) } }
    private func trim(_ most: Double) {
        var seconds = kept.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
        while seconds > most, let first = kept.first {
            seconds -= Double(first.frameLength) / first.format.sampleRate
            kept.removeFirst()
        }
    }
    /// Open, but nothing comes any more. Its end is noticed below and it connects again. `same`: it may only have been a cough or music, and
    /// that is no reason to leave the better service.
    func renew(same: Bool = false) {
        (open, stays) = (false, same)
        socket?.cancel(with: .goingAway, reason: nil)
    }

    private func connect(_ choices: [(Keys.Service, String)], _ vocabulary: [String]) {
        guard wanted, socket == nil else { return }
        let (service, key) = choices[max(0, tries) % choices.count]
        queue.sync { (converter, waiting) = (nil, Data()) }
        let isDirect = service == .elevenLabs
        var url = URLComponents(
            string: isDirect
                ? (host ?? "wss://api.elevenlabs.io") + "/v1/speech-to-text/realtime" : (host ?? "wss://openrouter.ai") + "/api/alpha/realtime")!
        url.queryItems =
            [
                isDirect ? URLQueryItem(name: "model_id", value: "scribe_v3_live") : URLQueryItem(name: "model", value: "elevenlabs/scribe-v3-live"),
                URLQueryItem(name: "language_code", value: language.code),
                URLQueryItem(name: "audio_format", value: "pcm_16000"), URLQueryItem(name: "commit_strategy", value: "manual"),
            ] + (isDirect ? vocabulary.prefix(40).map { URLQueryItem(name: "keyterms", value: $0) } : [])  // OpenRouter refuses them
        var request = URLRequest(url: url.url!)
        request.setValue(isDirect ? key : "Bearer " + key, forHTTPHeaderField: isDirect ? "xi-api-key" : "Authorization")
        let new = Self.web.webSocketTask(with: request)
        socket = new
        new.resume()
        listen(new) { [weak self] in
            guard let self, self.socket === new else { return }
            self.socket = nil
            self.open = false
            self.queue.async { self.line = nil }
            if !self.stays { self.tries += 1 }
            self.stays = false
            guard self.wanted else { return }
            self.onBreak?()
            // The other service at once; when both are away, less and less often.
            let wait = self.tries < choices.count ? 0 : min(10, Double(self.tries - choices.count) + 0.5)
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.connect(choices, vocabulary) }
        }
    }

    private func listen(_ from: URLSessionWebSocketTask, _ ended: @escaping () -> Void) {
        from.receive { [weak self] result in
            DispatchQueue.main.async {
                guard case .success(let message) = result else {
                    log("cloud ear ended")
                    ended()
                    return
                }
                if self?.socket === from, case .string(let text) = message,
                    let event = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
                {
                    self?.heard(event)
                }
                self?.listen(from, ended)
            }
        }
    }

    private func heard(_ event: [String: Any]) {
        let text = (event["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Only words show that it works: an account without credit is greeted too. After its next break the best service is tried first again.
        if !text.isEmpty { tries = -1 }
        switch event["message_type"] as? String {
        case "session_started":
            open = true
            let now = socket
            log("cloud ear ready")
            queue.async {
                self.line = now
                self.kept.forEach(self.pass)
            }
        case "partial_transcript" where !text.isEmpty:
            onText?(text, false)
        case "committed_transcript": onText?(text, true)
        case let kind? where event["error"] != nil: log("cloud ear \(kind)")
        default: break
        }
    }

    /// From the audio thread.
    func feed(_ buffer: AVAudioPCMBuffer) {
        guard let copy = buffer.copy() as? AVAudioPCMBuffer else { return }
        queue.async { [self] in
            kept.append(copy)
            trim(Self.most)
            pass(copy)
        }
    }
    /// In the form the service wants, a tenth of a second at a time. Only on `queue`.
    private func pass(_ copy: AVAudioPCMBuffer) {
        guard let line else { return }
        if converter?.inputFormat != copy.format {
            converter = AVAudioConverter(from: copy.format, to: Self.format)
            if copy.format.channelCount > 2 { converter?.channelMap = [0] }  // without it a sound card with four inputs is silent
        }
        let room = AVAudioFrameCount(Double(copy.frameLength) * Self.format.sampleRate / copy.format.sampleRate) + 64
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: room) else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : copy
        }
        waiting.append(Data(bytes: out.int16ChannelData![0], count: Int(out.frameLength) * 2))
        if waiting.count >= Self.chunk { send(to: line, commit: false) }
    }

    /// The final text of what was said so far. No service writes it by itself: `Listener` asks as soon as the voice stops.
    func finish() {
        guard open, let socket else { return }
        queue.async { [self] in
            if waiting.count < Self.chunk { waiting.append(Data(count: Self.chunk)) }
            send(to: socket, commit: true)
        }
    }

    private func send(to socket: URLSessionWebSocketTask, commit: Bool) {
        let audio = waiting.base64EncodedString()
        waiting = Data()
        socket.send(.string(#"{"message_type":"input_audio_chunk","audio_base_64":"\#(audio)","commit":\#(commit),"sample_rate":16000}"#)) { _ in }
    }
}
