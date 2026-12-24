import Foundation

/// `claude` or `codex`, opened the way his own terminal opens it. He is signed in there: Suflör never sees the sign-in. An open one answers one
/// question, forgets it and waits for the next. Nobody holds it any more: it ends.
final class Program {
    private let process = Process(), input = Pipe(), output = Pipe()
    /// What it writes, a line at a time.
    private let events: AsyncStream<[String: Any]>
    private var heard = Date(), asked = 0
    /// Its instructions. Not in its arguments: everybody on this Mac can read those.
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("suflor-brief-\(UUID().uuidString)")

    private init(_ arguments: [String], _ system: String = "") throws {
        let (events, feed) = AsyncStream<[String: Any]>.makeStream()
        self.events = events
        if !system.isEmpty {
            FileManager.default.createFile(atPath: file.path, contents: Data(system.utf8), attributes: [.posixPermissions: 0o600])
        }
        Self.prepare(process, arguments + (system.isEmpty ? [] : ["--system-prompt-file", file.path]))
        (process.standardInput, process.standardOutput) = (input, output)
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)  // when it has ended, writing to it must not end the app
        var rest = Data()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let new = handle.availableData
            guard !new.isEmpty else {
                handle.readabilityHandler = nil
                return feed.finish()
            }
            self?.heard = Date()
            rest += new
            while let end = rest.firstIndex(of: 10) {
                if let event = try? JSONSerialization.jsonObject(with: rest[..<end]) as? [String: Any] { feed.yield(event) }
                rest = Data(rest[(end + 1)...])
            }
        }
        try process.run()
        Self.lock.withLock { Self.all.add(self) }
    }
    deinit { end() }
    private func end() {
        try? FileManager.default.removeItem(at: file)
        if process.isRunning { process.terminate() }
    }

    private func tell(_ message: [String: Any]) {
        try? input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: message) + Data("\n".utf8))
    }

    /// Instructions that a crash has left behind.
    static func tidy() {
        let folder = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("suflor-brief-") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    // MARK: The open ones

    private static var open: [String: [Program]] = [:]
    /// Also those that are answering just now.
    private static let all = NSHashTable<Program>.weakObjects()
    private static let lock = NSLock()
    /// The app ends, and then nobody lets go of them.
    static func stopAll() {
        let programs = lock.withLock {
            open = [:]
            return all.allObjects
        }
        for program in programs { program.end() }
    }
    /// Codex keeps something of every question, about 2 MB: after this many a new one is opened.
    private static let most = 50

    private static func take(_ key: String) -> Program? { lock.withLock { open[key]?.popLast() } }
    private func wait(_ key: String) {
        asked += 1
        guard asked < Self.most else { return }
        Self.lock.withLock { Self.open[key, default: []].append(self) }
        let count = asked
        DispatchQueue.global().asyncAfter(deadline: .now() + 600) { [weak self] in  // the call is over
            Self.lock.withLock { Self.open[key]?.removeAll { $0 === self && $0.asked == count } }
        }
    }

    // MARK: Asking

    /// `patience`: seconds without a sign.
    static func ask(_ source: API.Source, _ job: Job, _ system: String, _ text: String, _ patience: Double, _ say: (String) -> Void) async throws {
        let key = source == .codex ? "codex" : API.model(job).claude + system
        let program: Program
        if let open = take(key) {
            program = open
        } else {
            program = source == .codex ? try await Program(["codex", "app-server"] + bare()) : try Program(claude(job), system)
        }
        program.heard = Date()
        let watch = Task { [weak program] in
            while let last = program?.heard, last.ago < patience { try await Task.sleep(for: .seconds(patience - last.ago)) }
            try Task.checkCancellation()
            program?.process.terminate()
        }
        defer { watch.cancel() }
        try await source == .codex ? program.askCodex(job, system, text, say) : program.askClaude(text, say)
        watch.cancel()  // before somebody else takes it
        program.wait(key)
    }

    /// Without his settings, his tools and his own instructions, and nothing is written down.
    private static func claude(_ job: Job) -> [String] {
        [
            "claude", "-p", "--model", API.model(job).claude, "--effort", API.model(job).effort, "--tools", "", "--setting-sources", "",
            "--strict-mcp-config", "--safe-mode", "--no-chrome", "--permission-prompts", "none", "--no-session-persistence", "--input-format",
            "stream-json", "--output-format", "stream-json",
            "--include-partial-messages", "--verbose",
        ]
    }
    private func askClaude(_ text: String, _ say: (String) -> Void) async throws {
        // "@~/file" would make it read that file and send it along, whoever wrote or said it.
        func write(_ text: String) {
            tell(["type": "user", "message": ["role": "user", "content": text.replacingOccurrences(of: "@", with: "@ ")]])
        }
        if asked > 0 { for await event in events where event["type"] as? String == "result" { break } }  // it has forgotten the one before
        // "/export" would be a command, whoever said it.
        write(text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/") ? "They said: " + text : text)
        var isSilent = true
        for await event in events {
            if let part = ((event["event"] as? [String: Any])?["delta"] as? [String: Any])?["text"] as? String {
                isSilent = false
                say(part)
            } else if event["type"] as? String == "result" {
                let whole = event["result"] as? String ?? ""
                if event["is_error"] as? Bool == true { throw Trouble(whole) }
                if isSilent { say(whole) }
                try? FileManager.default.removeItem(at: file)  // it knows them now
                return write("/clear")
            }
        }
        throw Trouble(tr("It stopped without an answer."))
    }

    private func askCodex(_ job: Job, _ system: String, _ text: String, _ say: (String) -> Void) async throws {
        if asked == 0 {
            tell(["id": 0, "method": "initialize", "params": ["clientInfo": ["name": "suflor", "title": "Suflör", "version": "1"]]])
            tell(["method": "initialized"])
        }
        let (model, effort, _) = API.model(job), number = asked + 1
        tell([
            "id": number, "method": "thread/start",
            "params": [
                "model": model, "baseInstructions": system, "ephemeral": true, "sandbox": "read-only", "approvalPolicy": "on-request",
            ],
        ])
        for await event in events {
            let about = event["params"] as? [String: Any] ?? [:], turn = about["turn"] as? [String: Any]
            if let error = event["error"] as? [String: Any] { throw Trouble(error["message"] as? String ?? "") }
            // It may only think and write. Whatever tool it reaches for, or asks for, ends it: what the other side says must never use one.
            let step = (about["item"] as? [String: Any])?["type"] as? String
            if event["id"] != nil && event["method"] != nil || step.map({ !Self.harmless.contains($0) }) == true {
                process.terminate()
                throw Trouble(tr("Codex wanted to use a tool and was stopped."))
            }
            if event["id"] as? Int == number, let thread = (event["result"] as? [String: Any])?["thread"] as? [String: Any] {
                tell([
                    "id": -number, "method": "turn/start",
                    "params": ["threadId": thread["id"] ?? "", "effort": effort, "input": [["type": "text", "text": text]]],
                ])
            } else if event["method"] as? String == "item/agentMessage/delta" {
                say(about["delta"] as? String ?? "")
            } else if event["method"] as? String == "turn/completed" {
                if let error = turn?["error"] as? [String: Any] { throw Trouble(error["message"] as? String ?? "") }
                return
            }
        }
        throw Trouble(tr("It stopped without an answer."))
    }
    /// Codex without his servers, his tools and the program he has it call after every answer. It refuses to start when it does not know a feature, so only those are named that this one has.
    private static func bare() async throws -> [String] {
        // Codex is asked twice for it the first time: on a thread that may wait.
        let known = await withCheckedContinuation { back in DispatchQueue.global().async { back.resume(returning: switches) } }
        guard let known else { throw Trouble(tr("This Codex is too old. Update it.")) }
        return known
    }
    private static let harmless: Set = ["userMessage", "agentMessage", "reasoning", "plan", "contextCompaction"]
    /// Kept once it is known; after a failure it is looked up again.
    private static var known: [String]?
    private static var switches: [String]? {
        if let known = lock.withLock({ known }) { return known }
        let new = lookUp()
        lock.withLock { known = new }
        return new
    }
    private static func lookUp() -> [String]? {
        let known = String(decoding: run(["codex", "features", "list"]).output, as: UTF8.self).split(separator: "\n").map {
            String($0.prefix { $0 != " " })
        }
        // Without this name his shell could not be switched off, and what the other side says must never reach one.
        guard known.contains("shell_tool") else { return nil }
        let features = [
            "shell_tool", "shell_snapshot", "unified_exec", "code_mode_host", "multi_agent", "multi_agent_v2", "memories", "goals", "hooks",
            "plugins",
            "remote_plugin", "apps", "browser_use", "browser_use_external", "browser_use_full_cdp_access", "computer_use", "in_app_browser",
            "in_app_local_automation", "view_image", "image_generation", "external_agent_memory_import", "skill_mcp_dependency_install", "sleep_tool",
            "tool_suggest", "workspace_dependencies",
        ].filter(known.contains).flatMap { ["--disable", $0] }
        // His servers stay out of it, so it has to be known which there are.
        guard let servers = try? JSONSerialization.jsonObject(with: run(["codex", "mcp", "list", "--json"] + features).output) as? [[String: Any]]
        else { return nil }
        return features
            + [
                "web_search=\"disabled\"", "project_doc_max_bytes=0", "skills.include_instructions=false", "notify=[]",
                // One table: a name may have a dot in it.
                "mcp_servers={" + servers.compactMap { $0["name"] as? String }.map { "\(quoted($0))={enabled=false}" }.joined(separator: ",") + "}",
            ].flatMap { ["-c", $0] }
    }
    private static func quoted(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    // MARK: As in his terminal

    enum State { case missing, signedOut, signedIn }
    static func state(_ source: API.Source) -> State {
        switch run([source.rawValue] + (source == .codex ? ["login", "status"] : ["auth", "status"])).status {
        case 0: .signedIn
        case 127: .missing  // that is how `env` says that there is no such program
        default: .signedOut
        }
    }

    private static func prepare(_ process: Process, _ arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardError = FileHandle.nullDevice
    }
    /// The Dock tells an app nothing about where his programs are. His shell knows, so it is asked once.
    private static let environment: [String: String] = {
        let own = ProcessInfo.processInfo.environment
        if isPretended { return own.merging(["PATH": resource("../../../tests/programs").path + ":/usr/bin:/bin"]) { $1 } }
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: own["SHELL"] ?? "/bin/zsh")
        shell.arguments = ["-lic", "printf '\\0'; /usr/bin/env -0"]  // what the shell says before that is no part of it
        shell.standardError = FileHandle.nullDevice
        let lines = finish(shell).output.split(separator: 0, omittingEmptySubsequences: false).dropFirst()
        let all = lines.map { String(decoding: $0, as: UTF8.self).split(separator: "=", maxSplits: 1).map(String.init) }.filter { $0.count == 2 }
        // A shell that says nothing in time: the places where such programs usually are.
        guard !all.isEmpty else {
            let places = ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin", own["PATH"] ?? "/usr/bin:/bin"]
            return own.merging(["PATH": places.joined(separator: ":")]) { $1 }
        }
        // What they need to run and to find his sign-in. The keys in his shell are for other programs and are not handed on.
        let needed: Set = [
            "PATH", "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "TERM", "CLAUDE_CONFIG_DIR", "CODEX_HOME", "NODE_EXTRA_CA_CERTS",
            "SSL_CERT_FILE", "SSL_CERT_DIR", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
        ]
        return Dictionary(
            all.map { ($0[0], $0[1]) }.filter { needed.contains($0.0.uppercased()) || $0.0.hasPrefix("LC_") || $0.0.hasPrefix("XDG_") }
        ) { $1 }
    }()
    private static func run(_ arguments: [String]) -> (output: Data, status: Int32) {
        let process = Process()
        prepare(process, arguments)
        return finish(process)
    }
    private static func finish(_ process: Process) -> (output: Data, status: Int32) {
        let output = Pipe()
        (process.standardInput, process.standardOutput) = (FileHandle.nullDevice, output)
        guard (try? process.run()) != nil else { return (Data(), 127) }
        var all = Data()
        let isRead = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            all = output.fileHandleForReading.readDataToEndOfFile()
            isRead.signal()
        }
        guard isRead.wait(timeout: .now() + 10) == .success else {
            kill(process.processIdentifier, SIGKILL)  // a shell that waits for something does not listen to less
            return (Data(), -1)
        }
        process.waitUntilExit()
        return (all, process.terminationStatus)
    }
}
