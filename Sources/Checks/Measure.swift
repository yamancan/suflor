import Foundation

/// `Suflor --measure`: really asks the AI, so it costs a little and is no part of check.sh. `--measure General` asks one kind only. With an OpenRouter key from the pipe
/// (`pbpaste | Suflor --measure`), which stays in memory and is never printed; without one it asks the programs he is signed in to.
func measure() {
    Keys.set(isatty(0) == 0 ? readLine() ?? "" : "", for: .openRouter)  // typed by hand nothing is waited for
    Task { @MainActor in
        API.Sources.shared.look()
        while API.Sources.shared.programs.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        print("asked: \(API.Sources.shared.ready.map(\.name))")
        for kind in Trial.kinds where args.last == "--measure" || args.last == kind { await measureAnswers(kind) }
        for (model, used) in API.used { print("\(model): \(used.read) tokens in, \(used.kept) of them cached, \(used.written) out") }
        exit(0)
    }
    RunLoop.main.run()
}

/// The questions of one kind of meeting on the way they take in a call, three at a time.
@MainActor private func measureAnswers(_ kind: String) async {
    struct Result { let row: [String], text: String, first: Double, done: Double }
    let trial = Trial(kind), brief = trial.brief, rows = trial.rows
    Current.now = Current(brief)
    let entries = brief.entries, matcher = Matcher(entries),
        pairs = (0..<3).map { _ in
            AnswerPair(entries: entries, facts: brief.knowledge, numbers: Numbers.all(in: brief.knowledge, language.code).union(["100"]))
        }
    func ask(_ row: [String], _ pair: AnswerPair) async -> Result {
        if let clear = matcher.clear(row[1]), !clear.isOpen { return Result(row: row, text: "#" + clear.id, first: 0, done: 0) }
        let start = Date()
        var first = 0.0
        return await withCheckedContinuation { back in
            pair.ask(row[1]) { text, done in
                if first == 0, !text.isEmpty { first = start.ago }
                if done { back.resume(returning: Result(row: row, text: text, first: first, done: start.ago)) }
            }
        }
    }
    _ = await ask(["-", "Can you hear me?"], pairs[0])  // opens the connection, as the app does before a call
    var results: [Result] = []
    for from in stride(from: 0, to: rows.count, by: 3) {
        await withTaskGroup(of: Result.self) { group in
            for (row, pair) in zip(rows[from..<min(from + 3, rows.count)], pairs) { group.addTask { await ask(row, pair) } }
            for await one in group { results.append(one) }
        }
    }
    let answers = Set(entries.filter { !$0.isOpen }.map(\.id))
    var right = 0, wanted = 0, wrong = 0, bridges = 0
    for one in results {
        let expected = Set(one.row[0].split(separator: "|").map(String.init)).intersection(answers)
        let shown = one.text.split(separator: "#").map { String($0.prefix { !$0.isWhitespace }) }.filter {
            one.text.hasPrefix("#") && answers.contains($0)
        }
        let isRight = !expected.isEmpty && !Set(shown).isDisjoint(with: expected)
        if !expected.isEmpty { wanted += 1 }
        if isRight { right += 1 } else if !shown.isEmpty { wrong += 1 } else if one.text.hasPrefix(Card.bridge) { bridges += 1 }
        let mark =
            isRight ? "right " : !shown.isEmpty ? "WRONG " : one.text.hasPrefix(Card.bridge) ? "bridge" : expected.isEmpty ? "answer" : "MISSED"
        print("\(mark) \(String(format: "%.2f %.2f", one.first, one.done)) s | \(one.row[1])\n       \(one.text)")
    }
    let times = results.map(\.first).filter { $0 > 0 }.sorted()
    print("\(kind): prepared answers found: \(right) of \(wanted), a wrong one shown: \(wrong), bridges: \(bridges)")
    if times.isEmpty { return print("no answer came") }
    print(String(format: "first word: half of them within %.2f s, nine of ten within %.2f s", times[times.count / 2], times[times.count * 9 / 10]))
}
