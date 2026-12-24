import Foundation

/// Who answers: OpenRouter, then `claude`, then `codex`. All of them are pretended, see tests.
func checkSources() {
    Task { @MainActor in
        let port = 40_000 + Int(getpid()) % 9000, server = Process(), sources = API.Sources.shared
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["python3", resource("../../../tests/fake_ai.py").path, "\(port)", "openrouter", "/dev/null"]
        try! server.run()
        setenv("SUFLOR_API", "http://127.0.0.1:\(port)", 1)
        defer { server.terminate(); exit(0) }
        @Sendable func ask(_ text: String) async -> [String] {
            do { return try await API.once(.quick, "Be short.", text, patience: 1.5).split(separator: " ").map(String.init) } catch {
                return [error.localizedDescription]
            }
        }
        report(await ask("One").first?.contains("sign in") == true, "nobody there: it says what to do")

        sources.look()
        while sources.programs.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        report(
            sources.ready == [.claude, .codex] && Program.state(.openRouter) == .missing, "it finds the programs, and notices one that is not there")
        let first = await ask("One"), second = await ask("Two")
        report(
            first.count == 4 && first[2...] == ["1", "One"] && second[2...] == ["1", "Two"] && first[1] == second[1],
            "the same program answers again and has forgotten the question before \(first) \(second)")
        async let left = ask("Left"), right = ask("Right")
        let both = await [left, right]
        report(both[0].last == "Left" && both[1].last == "Right" && both[0][1] != both[1][1], "two questions at once: none waits for the other")

        var answered = 0
        for _ in 0..<60 {
            async let a = ask("A"), b = ask("B"), c = ask("C"), d = ask("D")
            answered += await [a, b, c, d].count { $0.first == "claude" }
        }
        report(answered == 240, "240 questions, four at a time: programs are renewed on the way and no answer is lost [\(answered)]")

        var since = Date()
        let stuck = await ask("STUCK")
        report(stuck == ["codex", "t1", "STUCK"] && since.ago < 3, "Claude is stuck: Codex goes on [\(Int(since.ago * 1000)) ms]")
        since = Date()
        let next = await ask("Three")
        report(next == ["codex", "t2", "Three"] && since.ago < 1, "and the next question does not wait for Claude \(next)")
        report(await ask("BOTH QUIT") == ["It stopped without an answer."] && sources.failed.count == 2, "nobody can: an error, and no waiting")
        report(await ask("Four").first == "claude", "after that they are asked again, the best first")
        report(await ask("@~/file").joined(separator: " ").hasSuffix("@ ~/file"), "nothing that was said makes Claude open a file")
        report(await ask("/export").joined(separator: " ").hasSuffix("They said: /export"), "nor run a command")
        let pid = Int32(await ask("Last").dropFirst().first ?? "") ?? 0
        Program.stopAll()
        try? await Task.sleep(for: .milliseconds(300))
        report(pid > 0 && kill(pid, 0) != 0, "the app ends: so do the programs it opened")
        report(
            await ask("LIMIT").first == "codex" && sources.failed[.claude]?.why == "You've hit your limit",
            "over the limit: it is said in its own words")

        Keys.set("check", for: .openRouter)
        report(await ask("Five") == ["openrouter"], "with a key OpenRouter comes first")
        Settings.shared.asksFirst = .codex
        report(await ask("Mine").first == "codex", "he wants Codex first: it is asked first")
        Settings.shared.asksFirst = .openRouter
        Settings.shared.writer = .thinking
        report(
            API.model(.writing).gpt == API.model(.thinking).gpt && API.model(.quick).gpt != API.model(.thinking).gpt,
            "the larger model writes new answers, the quick one still chooses")
        Settings.shared.reset()
        report(await ask("BROKE").first == "codex" && sources.failed[.openRouter] != nil, "it is out of credit: the next one goes on")
        report(await ask("Six").first == "codex", "and the next question goes there at once")
        report(
            await ask("TOOL").first == "openrouter" && sources.failed[.codex]?.why.contains("tool") == true,
            "Codex reaches for a tool: it is stopped, and somebody else answers")
    }
    RunLoop.main.run()
}
