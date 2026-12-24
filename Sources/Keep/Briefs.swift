import AppKit
import Combine

/// All briefs on this Mac. Looks every two seconds whether an agent has saved something.
@Observable final class Briefs {
    static let shared = Briefs()
    private(set) var all: [Brief] = []
    /// His agent has finished this one, and he has not looked yet.
    var news: String?
    /// The meeting of this hour.
    struct Soon: Equatable {
        let name: String, minutes: Int
        var short: String { minutes > 0 ? tr("in \(minutes) min") : tr("now") }
        var long: String { minutes > 0 ? tr("In \(minutes) min") : tr("Now") }
    }
    private(set) var soon: Soon?
    /// The one in use has changed.
    let changed = PassthroughSubject<Void, Never>()
    private var seen: [String: String] = [:]
    private var fetching = Set<String>()
    private var timer: Timer?

    func watch() {
        look()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.look() }
    }

    func look() {
        defer { lookAhead() }
        let files = FileManager.default
        let folders = ((try? files.contentsOfDirectory(at: Brief.home, includingPropertiesForKeys: nil)) ?? []).filter {
            !$0.lastPathComponent.hasPrefix(".") && (try? files.attributesOfItem(atPath: $0.path)[.type] as? FileAttributeType) == .typeDirectory
        }
        // Times and sizes first: reading 30 briefs every two seconds would be waste.
        let now = Dictionary(folders.map { ($0.lastPathComponent, Self.trace($0)) }) { $1 }
        guard now != seen else { return }
        let old = Dictionary(all.map { ($0.name, $0) }) { $1 }
        let new = folders.map { folder -> Brief in
            let name = folder.lastPathComponent
            if let known = old[name], seen[name] == now[name] { return known }
            protect(folder)
            return Brief(folder)
        }
        // Not at the start: then all of them are old.
        if !seen.isEmpty, let done = new.first(where: { $0.state == .ready && old[$0.name].map { $0.state != .ready } ?? true }) { news = done.name }
        seen = now
        all = new
        if let mine = self[Store.chosen], let used = Current.now.brief, used.name == mine.name, used.stamp != mine.stamp { changed.send() }
    }
    /// Ten minutes late is still that meeting.
    private func lookAhead() {
        let near = all.compactMap { brief -> Soon? in
            guard !brief.isWholeDay, let time = brief.time, (-600...3600).contains(time.timeIntervalSinceNow) else { return nil }
            return Soon(name: brief.name, minutes: Int((time.timeIntervalSinceNow / 60).rounded(.up)))
        }.min { abs($0.minutes) < abs($1.minutes) }
        if soon != near { soon = near }
        // The words of a language are there before the call begins.
        guard !isCheck, !API.Sources.shared.ready.isEmpty else { return }
        for code in Set(all.map(\.language)) where code != "en" && fetching.insert(code).inserted { Task { _ = await Words.fetch(code) } }
    }
    private static func trace(_ folder: URL) -> String {
        Brief.files(folder).map { file in
            let found = try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(file).path)
            return "\(file) \((found?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) \(found?[.size] as? Int ?? 0)"
        }.joined(separator: "|") + Brief.others(folder).joined(separator: "|")
    }
    /// Nobody else on this Mac may read it.
    private func protect(_ folder: URL) {
        let files = FileManager.default
        try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        for file in Brief.files(folder)
        where (try? files.attributesOfItem(atPath: folder.appendingPathComponent(file).path)[.type] as? FileAttributeType) == .typeRegular {
            try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.appendingPathComponent(file).path)
        }
    }

    subscript(name: String) -> Brief? { all.first { $0.name == name } }
    /// The meeting that is now or today first, then the one used last, those without a date, those to come, those his agent has to write
    /// first, and those that are over.
    var ordered: [Brief] {
        func rank(_ brief: Brief) -> Double {
            guard let time = brief.time else { return brief.answered == 0 ? 900_000 : brief.name == Store.chosen ? 100 : 101 }
            let hours = time.timeIntervalSinceNow / 3600
            if brief.isWholeDay { return Calendar.current.isDateInToday(time) ? 12 : hours > 0 ? 200 + hours : 1_000_000 - hours }
            return abs(hours) < 12 ? abs(hours) : hours > 0 ? 200 + hours : 1_000_000 - hours
        }
        return all.sorted { (rank($0), $0.name.lowercased()) < (rank($1), $1.name.lowercased()) }
    }
    /// Those that can be used in a call.
    var likely: [Brief] { ordered.filter { $0.answered > 0 } }

    // MARK: Making one

    enum Mistake: LocalizedError {
        case name, taken, block
        case fewer(Int, Int)
        var errorDescription: String? {
            switch self {
            case .name: tr("Give it a name.")
            case .taken: tr("There already is a brief with this name.")
            case .block: tr("This is not a brief. Copy the reply of your agent first: it has a line like “=== qa.md”.")
            case .fewer(let old, let new): tr("There are \(old) answers now, and only \(new) in this reply.")
            }
        }
    }
    /// An empty folder: his agent fills it.
    func make(_ typed: String) throws -> Brief {
        let name = String(
            typed.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters)).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".-"))).prefix(60))
        guard !name.isEmpty else { throw Mistake.name }
        guard !all.contains(where: { $0.name.lowercased() == name.lowercased() }) else { throw Mistake.taken }
        let folder = Brief.home.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Brief.home.path)  // the names of his meetings too
        look()
        return self[name] ?? Brief(folder)
    }
    /// From an agent that cannot write files: one block with all of them.
    /// `anyway`: he has seen that it has fewer answers than there are.
    func paste(_ text: String, into brief: Brief, anyway: Bool = false) throws {
        // He pastes the instruction itself: it ends with such a block too, and some kinds have answers in it.
        if text.contains("\nHOW TO WORK\n") { throw Mistake.block }
        let parts = ("\n" + text.replacingOccurrences(of: "\r\n", with: "\n")).components(separatedBy: "\n=== ").dropFirst()
        var found: [String: String] = [:]
        for part in parts {
            let name = part.prefix { $0 != "\n" }.trimmingCharacters(in: CharacterSet(charactersIn: " =`"))
            // A plain name, never a path: it is written into the folder of the brief.
            if name.matches(#"^[\p{L}\p{N}][\p{L}\p{N} _-]*\.md$"#) {
                // The Mac takes "Pricing.md" and "pricing.md" for one file.
                let name = (Kind.files + brief.bytes.keys + found.keys).first { $0.lowercased() == name.lowercased() } ?? name
                found[name] = part.drop { $0 != "\n" }.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "`"))) + "\n"
            }
        }
        // A second reply may leave out what has not changed.
        found = found.filter { $0.value.contains { $0.isLetter } }
        guard !found.isEmpty, found["index.md"] != nil || brief.bytes["index.md"] != nil,
            found["qa.md"].map({ $0.hasPrefix("## ") || $0.contains("\n## ") }) ?? (brief.answered > 0)
        else { throw Mistake.block }
        if let new = found["qa.md"].map(Brief.answers), new < brief.answered, !anyway { throw Mistake.fewer(brief.answered, new) }
        for (name, text) in found {
            let url = brief.folder.appendingPathComponent(name)
            if brief.bytes[name] != nil { try Self.discard(url) }  // a wrong click can be undone
            try Data(text.utf8).write(to: url, options: .atomic)
        }
        look()
    }
    func delete(_ brief: Brief) throws {
        try Self.discard(brief.folder)
        look()
        if Store.chosen == brief.name {
            Store.chosen = ""
            changed.send()
        }
    }
    /// To the Trash. The checks leave nothing in his.
    private static func discard(_ url: URL) throws {
        if isCheck { try FileManager.default.removeItem(at: url) } else { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    }

    // MARK: What his agent is told

    func instruction(_ brief: Brief, kind: String) -> String {
        let kind = Kind.named(kind), files = kind?.parts.map { "=== \($0.file)\n\($0.template)" }.joined(separator: "\n") ?? ""
        return fill("brief", brief, ["files": files, "checklist": kind?.checklist ?? "", "kind": kind?.name ?? ""])
    }
    func revision(_ brief: Brief) -> String {
        let names = Kind.named(brief.kind)?.parts.map(\.file).joined(separator: ", ") ?? ""
        return fill("revise", brief, ["problems": brief.problems.map { "- " + $0 }.joined(separator: "\n"), "names": names])
    }
    /// After the call, for his agent: what he had no answer for first, then the questions that came in other words. Nothing new: nil.
    struct Lesson {
        let text: String, asked: Int, open: Int
        var summary: String {
            (asked == 1 ? tr("1 question was asked.") : tr("\(asked) questions were asked.")) + " "
                + (open == 0 ? tr("Some came in other words.") : tr("\(open) had no answer ready."))
        }
    }
    func lesson(_ brief: Brief, _ asked: [(Answered, Entry?)]) -> Lesson? {
        // As the brief is today, also when nothing was on screen: what is prepared by now is not new.
        let entries = brief.entries.filter { !$0.isOpen }, matcher = Matcher(entries, brief.spoken)
        let asked = asked.map { one, shown in (one, entries.first { $0.id == shown?.id } ?? matcher.clear(one.title) ?? shown) }
        let new = asked.filter { $0.1 == nil }.map { one, _ in
            "- \(oneLine(one.question))\n  What I said: \(one.said.isEmpty ? "nothing was heard" : oneLine(one.said))"
        }
        let others = asked.compactMap { one, entry -> String? in
            guard let entry, !entry.variants.contains(where: { Follower.split($0) == Follower.split(one.title) }) else { return nil }
            return "- \(oneLine(one.title))\n  Prepared as: \(entry.title)"
        }
        if new.isEmpty, others.isEmpty { return nil }
        let parts = [("I had no answer for:", new), ("Asked in other words:", others)].filter { !$0.1.isEmpty }
        let text = fill("after", brief, ["asked": parts.map { ([$0.0] + $0.1).joined(separator: "\n") }.joined(separator: "\n\n")])
        return Lesson(text: text, asked: asked.count, open: new.count)
    }
    private func fill(_ file: String, _ brief: Brief, _ more: [String: String]) -> String {
        let text = (try? String(contentsOf: resource("agent/\(file).md"), encoding: .utf8)) ?? ""
        // In this order: the files and the checklist have names in them too.
        return ["asked", "files", "checklist", "problems", "names", "kind", "name", "folder"].reduce(text) { text, key in
            let value = more[key] ?? (key == "name" ? brief.name : key == "folder" ? brief.folder.path : "")
            return text.replacingOccurrences(of: "{{\(key)}}", with: value)
        }
    }
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
