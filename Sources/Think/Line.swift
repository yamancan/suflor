import Foundation

/// The text so far, and whether it is finished. Empty and finished means no answer came.
typealias Reply = (String, Bool) -> Void

/// What a job needs: an answer at once, good sentences, or time to think.
enum Job: String { case quick, writing, thinking }

/// One helper with one job and its own instructions.
/// Nothing is kept between questions, so they can run side by side and an old one cannot colour a new one; the long instructions come first and
/// stay the same, which is what the cache of every AI needs.
final class Line {
    private let job: Job, system: String
    private(set) var ready = false
    private var running = 0, wanted = false, tries = 0
    var idle: Bool { running == 0 }

    init(_ job: Job, _ system: String) {
        self.job = job
        self.system = system
    }

    /// Opens the connection and puts the instructions into the cache, so the first question does not pay for it.
    func start() {
        guard !wanted || !ready else { return }
        let isWarming = wanted
        (wanted, tries) = (true, 0)
        if !isWarming { warm() }
    }
    func stop() {
        wanted = false
        ready = false
        tries = 0
    }
    private func warm() {
        ask("Reply with the single word ready.") { [weak self] text, done in
            guard let self, done, self.wanted, !self.ready else { return }
            self.ready = !text.isEmpty
            self.tries += 1
            if self.ready { log("api warm \(self.job)") }
            guard !self.ready else { return }
            // Without internet, or with a wrong key, it goes on trying: he may put it right during the call.
            DispatchQueue.main.asyncAfter(deadline: .now() + min(20, Double(self.tries))) { if self.wanted { self.warm() } }
        }
    }

    /// `context` is the question and answer before this one.
    func ask(_ question: String, after context: String = "", _ reply: @escaping Reply) {
        running += 1
        let text = context.isEmpty ? question : "(Before this, \(context))\nThey said: \(question)"
        Task { @MainActor in
            var written = ""
            do {
                for try await part in API.stream(job, system, text) {
                    written += part
                    reply(Prompt.clean(written), false)
                }
            } catch {
                log("api \(job): \(error.localizedDescription)")
                written = ""
            }
            running -= 1  // before the reply: it may ask again
            reply(written.isEmpty ? "" : Prompt.clean(written), true)
        }
    }
}

/// The way to the AI. OpenRouter is the quickest and is asked first when there is a key; then the programs he is signed in to in his terminal.
/// He may put another one first. In any case the next one goes on for whoever fails, and for a minute it is asked first.
enum API {
    enum Source: String, CaseIterable {
        case openRouter, claude, codex
        var name: String { self == .openRouter ? "OpenRouter" : rawValue.capitalized }
    }
    /// Only used on the main thread, like everything that is shown.
    @Observable final class Sources {
        static let shared = Sources()
        /// Empty until they have been looked for.
        var programs: [Source: Program.State] = [:]
        var failed: [Source: (at: Date, why: String)] = [:]

        func look() {
            DispatchQueue.global().async {
                let found = Dictionary(uniqueKeysWithValues: [Source.claude, .codex].map { ($0, Program.state($0)) })
                DispatchQueue.main.async {
                    if self.programs != found { self.programs = found }
                }
            }
        }
        /// The one he wants to be asked first, and then the quickest.
        var ready: [Source] {
            let first = Settings.shared.asksFirst
            return ([first] + Source.allCases.filter { $0 != first }).filter {
                $0 == .openRouter ? !Keys.get(.openRouter).isEmpty : programs[$0] == .signedIn
            }
        }
        /// Who has just failed comes last.
        fileprivate var order: [Source] {
            let tired = Set(failed.filter { $0.value.at.ago < 60 }.keys)
            return ready.filter { !tired.contains($0) } + ready.filter(tired.contains)
        }
        fileprivate func note(_ source: Source, _ error: Error?) {
            if error != nil || failed[source] != nil { failed[source] = error.map { (Date(), $0.localizedDescription) } }
        }
    }

    /// Chosen from the model pages in December 2026. luna may skip thinking altogether, the programs do not offer that.
    static func model(_ job: Job) -> (gpt: String, effort: String, claude: String) {
        let models = models(job == .writing ? Settings.shared.writer : job)
        return (models.gpt, job == .thinking ? "medium" : "low", models.claude)
    }
    private static func models(_ job: Job) -> (gpt: String, claude: String) {
        switch job {
        case .quick: ("gpt-6-luna", "haiku")
        case .writing: ("gpt-6.2-sol", "sonnet")
        case .thinking: ("gpt-6.3-astra", "opus")
        }
    }
    static func name(_ job: Job, _ source: Source) -> String { source == .claude ? models(job).claude.capitalized : models(job).gpt }

    /// `patience`: seconds without a sign. During a call that is a stuck line, and shorter when somebody else can go on. Outside one there is time.
    static func stream(_ job: Job, _ system: String, _ text: String, patience: Double? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { out in
            let work = Task {
                let order = await MainActor.run { Sources.shared.order }
                var trouble: Error = Trouble(tr("There is no AI: sign in to Claude or Codex in your terminal, or add an OpenRouter key."))
                for (i, source) in order.enumerated() {
                    var hasBegun = false
                    let patience = patience ?? (i + 1 < order.count ? 3 : 8),
                        say = { (part: String) in
                            hasBegun = true
                            out.yield(part)
                        }
                    do {
                        try await source == .openRouter
                            ? openRouter(job, system, text, patience, say) : Program.ask(source, job, system, text, patience, say)
                        await MainActor.run { Sources.shared.note(source, nil) }
                        return out.finish()
                    } catch {
                        if Task.isCancelled { return }
                        log("\(source): \(error.localizedDescription)")
                        await MainActor.run { Sources.shared.note(source, error) }
                        trouble = error
                        if hasBegun { break }  // half an answer: whoever asked asks again
                    }
                }
                out.finish(throwing: trouble)
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
    static func once(_ job: Job, _ system: String, _ text: String, patience: Double = 8) async throws -> String {
        var all = ""
        for try await part in stream(job, system, text, patience: patience) { all += part }
        return all
    }

    // MARK: OpenRouter

    /// The checks put a server of their own here.
    private static let address = URL(
        string: isPretended
            ? ProcessInfo.processInfo.environment["SUFLOR_API"] ?? "http://127.0.0.1:9" : "https://openrouter.ai/api/v1/chat/completions")!
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpMaximumConnectionsPerHost = 12
        return URLSession(configuration: settings)
    }()
    private static func openRouter(_ job: Job, _ system: String, _ text: String, _ patience: Double, _ say: (String) -> Void) async throws {
        let (name, effort, _) = model(job)
        var request = URLRequest(url: address, timeoutInterval: patience)
        request.httpMethod = "POST"
        request.setValue("Bearer " + Keys.get(.openRouter), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "openai/" + name, "reasoning_effort": job == .quick ? "none" : effort, "stream": true,
            "stream_options": ["include_usage": true], "messages": [["role": "system", "content": system], ["role": "user", "content": text]],
        ])
        let (lines, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: break
        case 401, 403: throw Trouble(tr("The key is not valid."))
        case 402, 429: throw Trouble(tr("Your account is out of credit or over its limit."))
        default: throw Trouble(tr("The AI service did not answer (\(status))."))
        }
        for try await line in lines.lines where line.hasPrefix("data: ") && line != "data: [DONE]" {
            let event = try JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any]
            if let usage = event?["usage"] as? [String: Any] { count(name, usage) }
            if event?["error"] != nil { throw Trouble(tr("The AI stopped halfway.")) }
            let choice = (event?["choices"] as? [[String: Any]])?.first
            if let part = (choice?["delta"] as? [String: Any])?["content"] as? String, !part.isEmpty { say(part) }
        }
    }

    /// What the AI has read and written since the app began, by model.
    private(set) static var used: [String: (read: Int, kept: Int, written: Int)] = [:]
    private static let lock = NSLock()
    private static func count(_ model: String, _ usage: [String: Any]) {
        let kept = (usage["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int ?? 0
        lock.withLock {
            let now = used[model] ?? (0, 0, 0)
            used[model] = (now.read + (usage["prompt_tokens"] as? Int ?? 0), now.kept + kept, now.written + (usage["completion_tokens"] as? Int ?? 0))
        }
    }
}
