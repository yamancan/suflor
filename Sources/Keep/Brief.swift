import CryptoKit
import Foundation

/// A meeting brief: everything he wants at hand in one meeting, in a folder of its own that his agent writes and Suflör only reads.
/// ~/Suflor/briefs/<name>/ with the files of its kind, see Kind. Nothing is shared between two briefs.
struct Brief: Identifiable, Equatable {
    var id: String { name }
    let name: String, folder: URL
    /// The lines on top of index.md, by their name in small letters.
    private(set) var facts: [String: String] = [:]
    /// The heading of index.md. His agent knows the real name of the meeting, he may have typed only "monday".
    private(set) var title = ""
    private(set) var purpose = ""
    /// The files between the meeting and the questions: what its kind adds, such as his CV, and any background.
    private(set) var notes: [String: String] = [:]
    private(set) var questions: [Question] = []
    private(set) var bytes: [String: Int] = [:]
    /// How long each file is. Letters, not bytes: a Russian or Arabic brief may say as much as an English one.
    private(set) var letters: [String: Int] = [:]
    /// What the files look like now: changes with every letter.
    private(set) var stamp = ""
    /// What lies in the folder and is not read: a PDF, a picture.
    private(set) var others: [String] = []
    /// What is wrong with the form of it. What is missing in it is for his agent to find.
    private(set) var problems: [String] = []

    struct Question: Equatable {
        let title: String
        var wordings: [String] = [], answer = ""
    }
    /// Empty: his agent has not begun, or there is no answer yet. Revise: Suflör cannot read all of it, also when a file was forgotten.
    enum State { case empty, revise, ready }
    var state: State { !problems.isEmpty ? .revise : answered == 0 ? .empty : .ready }

    /// Room for a hundred questions with full answers. The AI reads all of it, so it cannot be without end.
    static let most = 60_000
    /// Checks get a folder of their own.
    static let home = (isCheck ? Store.home : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Suflor"))
        .appendingPathComponent("briefs")

    // MARK: Reading

    init(_ folder: URL) {
        self.folder = folder
        name = folder.lastPathComponent
        var texts: [String: String] = [:]
        let files = Self.files(folder)
        for file in files {
            let url = folder.appendingPathComponent(file)
            // Only a plain file of the brief itself: a link could lead anywhere on this Mac, and its text would go to the AI.
            guard let found = try? FileManager.default.attributesOfItem(atPath: url.path), found[.type] as? FileAttributeType == .typeRegular else {
                continue
            }
            bytes[file] = found[.size] as? Int ?? 0
            // Far too large is not read at all: it would only slow the app down.
            letters[file] = bytes[file]
            guard bytes[file]! <= Self.most * 5, let data = try? Data(contentsOf: url) else { continue }
            texts[file] = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(
                of: "\u{FEFF}", with: "")
            letters[file] = texts[file]!.count
        }
        readIndex(texts["index.md"] ?? "")
        questions = Self.questions(texts["qa.md"] ?? "")
        notes = texts.filter { $0.key != "index.md" && $0.key != "qa.md" }.mapValues(Self.filled)
        others = Self.others(folder)
        stamp = SHA256.hash(data: Data(files.map { "\($0)\n\(texts[$0] ?? "")\(bytes[$0] ?? 0)" }.joined().utf8)).prefix(12).map {
            String(format: "%02x", $0)
        }.joined()
        problems = check()
    }

    private mutating func readIndex(_ text: String) {
        let parts = text.components(separatedBy: "\n## ")
        title = Self.filled(
            text.split(separator: "\n").first { $0.hasPrefix("# ") }.map { $0.dropFirst(2).replacingOccurrences(of: "*", with: "") } ?? "")
        var open: String?  // "Terms:" with a list below it
        for line in parts[0].split(separator: "\n") {
            let line = line.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "-# \t"))
            guard let colon = line.firstIndex(of: ":") else {
                if let open, !line.isEmpty { facts[open] = [facts[open], line].compactMap(\.self).joined(separator: ", ") }
                continue
            }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased(),
                value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            open = value.isEmpty ? key : nil
            if !value.isEmpty, !value.hasPrefix("<") { facts[key] = value }
        }
        var rest: [String] = []
        for part in parts.dropFirst() {
            let title = part.prefix { $0 != "\n" }, text = Self.filled(String(part.drop { $0 != "\n" }))
            if !text.isEmpty { rest.append(title.lowercased().contains("purpose") ? text : "\(title)\n\(text)") }
        }
        purpose = rest.joined(separator: "\n\n")
    }
    /// Without what is still a gap in the template: "<the company>".
    private static func filled(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?m)^[-*> \t]*<[^>\n]*>[ \t]*$\n?"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// What his agent put beside the files of the template.
    private static func added(_ folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter {
            !$0.hasPrefix(".") && !Kind.files.contains($0.lowercased())
        }.sorted()
    }
    /// Every file that is read: those of the template first, then any other Markdown.
    static func files(_ folder: URL) -> [String] { Kind.files + added(folder).filter { isNote($0, in: folder) } }
    static func others(_ folder: URL) -> [String] { added(folder).filter { !isNote($0, in: folder) } }
    private static func isNote(_ file: String, in folder: URL) -> Bool {
        let found = try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(file).path)
        return file.lowercased().hasSuffix(".md") && found?[.type] as? FileAttributeType == .typeRegular
    }
    /// The files beside the template, read as background.
    var background: [String] { notes.keys.filter { !Kind.files.contains($0) }.sorted() }

    /// How many answers a reply has, before it takes the place of the file.
    static func answers(_ text: String) -> Int { questions(text).count { !$0.answer.isEmpty } }
    private static func questions(_ text: String) -> [Question] {
        ("\n" + text).components(separatedBy: "\n## ").dropFirst().compactMap { part in
            let lines = part.components(separatedBy: "\n")
            var question = Question(title: lines[0].trimmingCharacters(in: CharacterSet(charactersIn: " #*\t")))
            var answer: [String] = []
            for line in lines.dropFirst() {
                let line = line.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix(">") {
                    let wording = line.dropFirst().trimmingCharacters(in: .whitespaces)
                    if !wording.isEmpty { question.wordings.append(wording) }
                } else if !line.hasPrefix("```"), line != "---" {
                    answer.append(line)
                }
            }
            question.answer = answer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if isOpen(question.answer) { question.answer = "" }
            return question.title.isEmpty ? nil : question
        }
    }
    /// "TBD", "MISSING", "<my answer>": somebody meant to come back to it.
    private static func isOpen(_ answer: String) -> Bool {
        answer.matches(#"^\W*(tbd|todo|missing|n/?a|no answer( yet)?|unchanged|as before|<[^>]*>)\W*$"#)
            || answer.range(of: #"^\W*(TBD|TODO|MISSING)\b"#, options: .regularExpression) != nil
            || !answer.contains { $0.isLetter || $0.isNumber }
    }

    // MARK: What it says

    var with: String { facts["with"] ?? facts["company"] ?? name }
    var role: String { facts["role"] ?? "" }
    var person: String { facts["name"] ?? "" }
    var kind: String { facts["kind"] ?? "" }
    /// Who will be there.
    var people: String { facts["people"] ?? "" }
    var time: Date? {
        guard let text = facts["time"] else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        for pattern in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            format.dateFormat = pattern
            if let date = format.date(from: text) { return date }
        }
        return nil
    }
    /// Only the day is known.
    var isWholeDay: Bool { facts["time"]?.contains(":") != true }
    /// Codes. English is meant when nothing is said.
    var language: String { facts["meeting language"].flatMap(Self.code) ?? "en" }
    var spoken: Language { Language.of(language, Words.kept(language), for: native) }
    var native: String { facts["my language"].flatMap(Self.code) ?? "en" }
    /// "Spanish", "Español" and "es" are the same, and so are "English (US)", "British English" and "en-GB".
    static func code(_ text: String) -> String? {
        let text = text.lowercased().trimmingCharacters(in: .whitespaces)
        let start = String(text.prefix { !"-_(,/".contains($0) }).trimmingCharacters(in: .whitespaces)
        let codes = Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter { $0.count == 2 }
        func named(_ name: String) -> String? { codes.first { Language.name($0).lowercased() == name || Language.ownName($0).lowercased() == name } }
        if let whole = [text, start].lazy.compactMap({ name in codes.first { $0 == name } ?? named(name) }).first { return whole }
        return text.split { !$0.isLetter }.lazy.compactMap { named(String($0)) }.first
    }
    /// The names that may be spoken, and what may be written instead: "Acme (ackme, act me), Kubernetes".
    var terms: (names: [String], misheard: [String: String]) {
        var names: [String] = [], misheard: [String: String] = [:]
        let text = discreet(facts["terms"] ?? "")
        let form = try! NSRegularExpression(pattern: #"([^,;()]+)(?:\(([^)]*)\))?"#)
        for match in form.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let term = Range(match.range(at: 1), in: text).map { text[$0].trimmingCharacters(in: .whitespaces) } ?? ""
            guard !term.isEmpty else { continue }
            names.append(term)
            guard let others = Range(match.range(at: 2), in: text) else { continue }
            for other in text[others].split(separator: ",") { misheard[other.trimmingCharacters(in: .whitespaces)] = term }
        }
        return (names, misheard.filter { !$0.key.isEmpty })
    }

    /// Every question, as the call uses them, also the ones without an answer: otherwise the answer beside it would show up. The tag is
    /// made of the question, so it stays the same while he works on the answer.
    var entries: [Entry] {
        var taken = Set<String>()
        return questions.map { question in
            var tag = Self.tag(question.title), n = 2
            while !taken.insert(tag).inserted { (tag, n) = (Self.tag(question.title) + "_\(n)", n + 1) }
            let keys = question.answer.components(separatedBy: "**").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
            let answer = question.answer.replacingOccurrences(of: "**", with: "")
            return Entry(
                id: tag, title: question.title, sec: max(15, answer.wordCount * 60 / 130), variants: [question.title] + question.wordings,
                answer: answer, keys: keys)
        }
    }
    private static func tag(_ title: String) -> String {
        let plain = (title.applyingTransform(.toLatin, reverse: false) ?? title).folding(
            options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        let words = plain.replacingOccurrences(of: "\u{131}", with: "i").split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let tag = words.isEmpty ? "question" : words.prefix(7).joined(separator: "_").lowercased()
        return ["new", "none", "more", "same"].contains(where: tag.hasPrefix) ? "q_" + tag : tag  // these mean something else
    }
    /// Everything the AI may use about him and the other side.
    var knowledge: String {
        let said = questions.filter { !$0.answer.isEmpty }.map { "\($0.title)\n\($0.answer.replacingOccurrences(of: "**", with: ""))" }.joined(
            separator: "\n\n")
        return discreet(
            [
                ("THE MEETING", purpose), ("HIS OWN ANSWERS (they win over everything below)", said),
                ("BACKGROUND", (Kind.files + background).compactMap { notes[$0] }.joined(separator: "\n\n")),
            ].filter { !$0.1.isEmpty }
                .map { "\($0)\n\($1)" }.joined(separator: "\n\n"))
    }

    // MARK: Can Suflör read it?

    var answered: Int { questions.count { !$0.answer.isEmpty } }
    var size: Int { letters.values.reduce(0, +) }
    var isTooLarge: Bool { size > Self.most }
    /// The most important first.
    private func check() -> [String] {
        guard bytes["index.md"] != nil || bytes["qa.md"] != nil else { return [] }  // his agent has not begun
        return checkFiles() + checkFacts() + checkQuestions() + checkSecrets()
    }
    private func checkFiles() -> [String] {
        var found = ["index.md", "qa.md"].filter { bytes[$0] == nil }.map { tr("\($0) is missing.") }
        if !others.isEmpty {
            found.append(tr("Suflör reads only Markdown, not \(others.joined(separator: ", ")). What matters in it belongs in a .md file."))
        }
        if isTooLarge {
            let largest = letters.max { $0.value < $1.value }!
            found.append(
                tr(
                    "Too long: \(size) letters of \(Self.most). \(largest.key) alone has \(largest.value). It has to become \(size - Self.most) letters shorter."
                ))
        }
        return found
    }
    private func checkFacts() -> [String] {
        guard bytes["index.md"] != nil else { return [] }
        let labels = [("name", "Name"), ("role", "Role"), ("meeting language", "Meeting language"), ("my language", "My language")]
        var found = labels.filter { facts[$0.0] == nil }.map { tr("index.md does not say: \($0.1)") }
        for key in ["meeting language", "my language"] {
            if let given = facts[key], Self.code(given) == nil { found.append(tr("“\(given)” is not known as a language.")) }
        }
        // Later: questions are found by the spaces between words; use word enumeration when somebody needs one of these
        if ["zh", "ja", "th", "lo", "km", "my"].contains(language) {
            found.append(tr("Meetings in \(Language.name(language)) are not supported yet."))
        }
        if let given = facts["time"], time == nil {
            found.append(tr("The time “\(given)” cannot be read. Write it like 2026-12-31 14:00, in the time of this Mac."))
        }
        return found
    }
    private func checkQuestions() -> [String] {
        guard bytes["qa.md"] != nil else { return [] }
        if questions.isEmpty { return [tr("qa.md has no question that begins with ##.")] }
        // [X] and <X>, but not a link: [our prices](https://...) or <https://...>.
        let open = questions.filter { $0.answer.contains(#/\[[^\]\n]*\](?!\()|<(?!https?:)[^>\n]+>|_{3,}/#) }
        if open.isEmpty { return [] }
        return [tr("Something in brackets is still to be filled in (\(open.count)): ") + open.map { "“\($0.title)”" }.joined(separator: ", ")]
    }
    private func checkSecrets() -> [String] {
        // Never the secret itself: this text goes to the clipboard and on the screen.
        func holds(_ what: (String) -> Bool) -> String? {
            if let one = questions.first(where: { what(([$0.title, $0.answer] + $0.wordings).joined(separator: "\n")) }) {
                return "“\(one.title)”"
            }
            if let file = notes.first(where: { what($0.value) }) { return file.key }
            return what(([purpose] + facts.values).joined(separator: "\n")) ? "index.md" : nil
        }
        var found: [String] = []
        if let place = holds({ withoutSecrets($0) != $0 }) {
            found.append(tr("\(place) contains what looks like a password or a key. Take it out."))
        }
        let isPrivate = { (text: String) in
            let text = withoutSecrets(text)
            return discreet(text) != text.replacingOccurrences(of: #"[^\S\n]"#, with: " ", options: .regularExpression)
        }
        if let place = holds(isPrivate) { found.append(tr("\(place) contains an e-mail address or a phone number. The meeting does not need it.")) }
        return found
    }
}
