import Foundation
import AVFoundation
import AppKit
import SwiftUI

// MARK: - Measured on the Mac

/// One question of the other side and everything until the next one.
///
/// What the numbers can and cannot say. The app keeps the moment a piece of speech was finished, not when it began. A piece ends
/// after about 0.8 s of silence, and how long it took is guessed from its words at an ordinary speaking speed. Words the
/// recognizer missed make a piece look shorter, so a start or a pause can look longer than it was, never the other way round
/// by much. Good to about two seconds: the window writes every one of these numbers with "≈" or "at least".
struct Answered: Identifiable {
    enum Help: Equatable {
        case prepared(String)  // the id of the prepared answer
        case ai
        case none
    }
    /// One thing said by either side, with its guessed beginning.
    struct Line: Identifiable {
        let id: UUID
        let them: Bool
        let text: String
        let start, end: Date
    }

    let id: UUID  // the event of the question
    var question: String
    /// Everything said, in order. A line of the other side that asks nothing belongs to the question before it.
    var lines: [Line] = []
    var help = Help.none
    var cues: [String] = []
    var covered = Set<String>()
    /// The prepared answer that was on screen. Two shown as one ("intro+why_us") are found as well.
    func prepared(in entries: [Entry]) -> Entry? {
        guard case .prepared(let id) = help else { return nil }
        let parts = id.split(separator: "+").compactMap { part in entries.first { $0.id == part } }
        return parts.dropFirst().reduce(parts.first) { $0?.followed(by: $1) }
    }

    /// The app was paused here: silence around these moments means nothing.
    var breaks: [Date] = []

    /// Seconds from the other side's last word before he began. Nothing when he was not heard.
    var start: Double?
    /// From his first word to his last, pauses included, without the time the other side spoke in between.
    var spoke = 0.0
    /// The longest silence between two pieces of his answer. Nothing when it was heard as one piece.
    var pause: Double?
    /// To read: the sentence that asks, not everything that led to it.
    var title: String {
        let all = sentences(question)
        return all.last { Matcher.isQuestion($0) } ?? all.last ?? question
    }
    var said: String { lines.filter { !$0.them }.map(\.text).joined(separator: " ") }
}

extension Answered {
    /// The usual speed, for the length of an answer.
    private static let wordsPerSecond = 2.3
    /// Pieces of one question that come closer together than this belong together, as they do during the call.
    private static let sameQuestion = 8.0

    /// `asking`: the words that ask in the language of that call.
    static func measure(_ events: [Event], asking: [String] = language.cues) -> [Answered] {
        let shown = events.filter { $0.kind == .shown }.map { plain($0.text) }
        func asks(_ text: String) -> Bool {
            let words = plain(text)
            if shown.contains(where: { words.wordCount > 2 && $0.contains(words) || $0.wordCount > 2 && words.contains($0) }) { return true }
            // "And that was at Acme, right?" The app keeps his answer on screen then, and so does the report.
            if text.wordCount < 9, text.matches(#"\b(right|yeah|correct|really|is that so|makes? sense)[?.]?$"#) { return false }
            return Matcher.isQuestion(text, asking)
        }

        let inOrder = events.map { ($0, end: $0.at) }.sorted { $0.end < $1.end }  // the time of the last word
        var all: [Answered] = []
        var before = Date.distantPast  // the end of the line before
        for (event, end) in inOrder {
            let last = all.count - 1
            switch event.kind {
            case .them, .me:
                let guess = end - Double(event.text.wordCount) / wordsPerSecond
                let line = Line(id: event.id, them: event.kind == .them, text: event.text, start: max(before, guess), end: end)
                before = end
                if line.them, asks(event.text) {
                    if last >= 0, all[last].said.isEmpty, let end = all[last].lines.last?.end,
                        guess.timeIntervalSince(end) < sameQuestion
                    {
                        all[last].question += " " + event.text
                    } else {
                        all.append(Answered(id: event.id, question: event.text))
                    }
                }
                if !all.isEmpty { all[all.count - 1].lines.append(line) }
            case .shown:
                // An answer he went back to belongs to its own question.
                let words = plain(event.text)
                guard let i = all.lastIndex(where: { plain($0.question).contains(words) }) ?? all.indices.last else { continue }
                all[i].help = event.answer.map { $0 == "AI" ? .ai : .prepared($0) } ?? .none
                all[i].cues = event.points ?? []
            case .covered: if last >= 0 { all[last].covered.insert(event.text) }
            case .note: if last >= 0, event.text.hasPrefix("Listening") { all[last].breaks.append(end) }
            case .suggested: break
            }
        }

        // "That's how we work here." only looks like a question: nothing was shown and he said next to nothing.
        var kept: [Answered] = []
        for one in all {
            if !kept.isEmpty, one.help == .none, !one.question.contains("?"), one.said.wordCount < 5 {
                kept[kept.count - 1].lines += one.lines
                kept[kept.count - 1].breaks += one.breaks
            } else {
                kept.append(one)
            }
        }
        return kept.map { $0.measured() }
    }

    private func measured() -> Answered {
        var new = self
        new.covered.formIntersection(cues)
        guard let first = lines.firstIndex(where: { !$0.them }) else { return new }
        /// Nothing but his own silence lies between two moments.
        func unbroken(_ from: Date, _ to: Date) -> Bool { !breaks.contains { from < $0 && $0 < to } }

        if first > 0, unbroken(lines[first - 1].end, lines[first].start) {
            new.start = lines[first].start.timeIntervalSince(lines[first - 1].end)
        }
        new.spoke = lines[first].length
        for (old, now) in zip(lines[first...], lines[(first + 1)...]) where !now.them {
            guard !old.them, unbroken(old.end, now.end) else {
                new.spoke += now.length
                continue
            }
            new.spoke += now.end.timeIntervalSince(old.end)
            new.pause = max(new.pause ?? 0, now.start.timeIntervalSince(old.end))
        }
        return new
    }

    private static func plain(_ text: String) -> String { Follower.split(text).joined(separator: " ") }
}

extension Answered.Line {
    var length: Double { end.timeIntervalSince(start) }
}

// MARK: - Read by the AI

/// What the AI makes of a call. Kept as report.json beside the events.
struct Report: Codable {
    struct Note: Codable {
        let question: UUID
        let good, improve: String  // in his language
        let better: String  // spoken English
        /// Numbers in `better` that neither he nor the facts gave. He has to look at them himself.
        let unsure: [String]
    }
    let next: [String]  // what to practise, in his language
    let notes: [Note]

    struct Unreadable: Error {}

    static func brief(_ questions: [Answered], facts: String) -> String {
        let meeting = questions.enumerated().map { i, one in
            var text = "## \(i + 1)\n"
            text += one.lines.map { ($0.them ? "Other side: " : "Heard of him: ") + $0.text }.joined(separator: "\n")
            if one.said.isEmpty { text += "\nNothing was heard of him." }
            if let start = one.start {
                text += "\nBegan after about \(Int(start.rounded())) s, spoke for about \(Int(one.spoke.rounded())) s."
            }
            if let pause = one.pause { text += " Longest pause about \(Int(pause.rounded())) s." }
            if !one.cues.isEmpty {
                text +=
                    "\nCues on screen: "
                    + one.cues.map { $0 + (one.covered.contains($0) ? " (said)" : "") }.joined(separator: " | ")
            }
            return text
        }
        return "FACTS\n\(facts)\n\nMEETING\n\(meeting.joined(separator: "\n\n"))"
    }

    /// Takes what is usable from the reply. A note for no known question, or without text, is left out. No note is an error.
    static func read(_ reply: String, _ questions: [Answered], facts: String, _ code: String = "en") throws -> Report {
        guard let from = reply.firstIndex(of: "{"), let to = reply.lastIndex(of: "}"), from < to,
            let json = try? JSONSerialization.jsonObject(with: Data(reply[from...to].utf8)) as? [String: Any]
        else { throw Unreadable() }
        func text(_ value: Any?) -> String {
            (value as? String ?? "").replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var notes: [Note] = []
        for item in json["questions"] as? [Any] ?? [] {
            guard let found = item as? [String: Any], let n = found["n"] as? Int ?? Int(text(found["n"])),
                questions.indices.contains(n - 1)
            else { continue }
            let one = questions[n - 1]
            let better = text(found["better"])
            let (good, improve) = (text(found["good"]), text(found["improve"]))
            if (good + improve + better).isEmpty || notes.contains(where: { $0.question == one.id }) { continue }
            let known = Numbers.all(in: facts + " " + one.lines.map(\.text).joined(separator: " "), code)
            notes.append(
                Note(
                    question: one.id, good: good, improve: improve, better: better,
                    unsure: Numbers.all(in: better, code).subtracting(known).sorted()))
        }
        let next = (json["next"] as? [Any] ?? []).map(text).filter { !$0.isEmpty }.prefix(3)
        if notes.isEmpty { throw Unreadable() }
        return Report(next: Array(next), notes: notes)
    }

    static func ask(_ text: String, _ used: Session.Used?) async throws -> String {
        try await API.once(.thinking, Prompt.report(used), text, patience: 300)
    }
}

/// The reports being written now. They go on when he looks at another call or closes the window.
@MainActor final class Reports: ObservableObject {
    static let shared = Reports()
    @Published private(set) var working = Set<String>()
    @Published private(set) var failed = Set<String>()
    @Published private(set) var written: [String: Report] = [:]

    func write(
        _ session: Session, _ questions: [Answered], ask: @escaping (String, Session.Used?) async throws -> String = Report.ask
    ) {
        guard questions.contains(where: { !$0.said.isEmpty }), working.insert(session.id).inserted else { return }
        failed.remove(session.id)
        let used = session.used, facts = used?.knowledge ?? ""
        Task {
            do {
                let report = try Report.read(
                    await ask(discreet(Report.brief(questions, facts: facts)), used), questions, facts: facts, used?.language ?? "en")
                try JSONEncoder().encode(report).write(to: session.url.appendingPathComponent("report.json"), options: .atomic)
                written[session.id] = report
            } catch {
                log("report: \(error)")
                failed.insert(session.id)
            }
            working.remove(session.id)
        }
    }
}

extension Session {
    var report: Report? {
        try? JSONDecoder().decode(Report.self, from: Data(contentsOf: url.appendingPathComponent("report.json")))
    }
}
