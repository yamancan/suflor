import Foundation

/// A call that was kept: sessions/<yyyy-MM-dd-HHmmss>/ with meta.json, events.jsonl (one Event a line, in order),
/// and with audio them.m4a and me.m4a. The report adds report.json.
struct Session: Codable, Identifiable {
    var id: String { folder }
    let folder: String  // the name of the folder
    let started: Date
    var ended: Date?
    var interview: String  // the name of the brief
    var audio: Bool  // has sound: second 0 of each file is `started`
    var url: URL { Self.root.appendingPathComponent(folder) }

    /// The brief as it was in this call.
    struct Used: Codable {
        let entries: [Entry], knowledge: String
        let person, role, language, native: String?
        var reads: Native? { native.map { Native(code: $0) } }
        var spoken: Language? { language.map { Language.of($0, Words.kept($0), for: native ?? "en") } }
        init?(_ now: Current) {
            guard let brief = now.brief else { return nil }
            (entries, knowledge, person, role, language, native) = (
                brief.entries, brief.knowledge, brief.person, brief.role, brief.language, brief.native
            )
        }
        func save(to session: Session) throws { try JSONEncoder().encode(self).write(to: session.usedFile, options: .atomic) }
    }
    var usedFile: URL { url.appendingPathComponent("brief.json") }
    var used: Used? { try? JSONDecoder().decode(Used.self, from: Data(contentsOf: usedFile)) }

    /// Checks never touch his own calls.
    static var root =
        isCheck ? FileManager.default.temporaryDirectory.appendingPathComponent("suflor-check-\(getpid())") : Store.sessions
    /// The folder being written now. Every other one without `ended` was cut off by a crash.
    static var live: String?

    /// Dates are written as ISO 8601 with fractions of a second: a session file must be readable by other programs too.
    private static let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, to in
            var box = to.singleValueContainer()
            try box.encode(date.formatted(format))
        }
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { from in
            try Date(from.singleValueContainer().decode(String.self), strategy: format)
        }
        return d
    }()

    static func all() -> [Session] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { url in
            // The name in the file is where things are deleted: it has to be its own.
            (try? decoder.decode(Session.self, from: Data(contentsOf: url.appendingPathComponent("meta.json"))))
                .flatMap { $0.folder == url.lastPathComponent ? $0 : nil }
        }
        .map(\.closed).sorted { $0.started > $1.started }
    }
    /// After a crash nobody wrote when it ended: the last event or sound tells.
    private var closed: Session {
        guard ended == nil, folder != Self.live else { return self }
        var session = self
        session.ended = files.filter { $0.pathExtension != "json" }.compactMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.max()
        return session
    }
    private var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
    }

    func save() throws { try Self.encoder.encode(self).write(to: url.appendingPathComponent("meta.json"), options: .atomic) }
    /// Bytes on the disk, all files together.
    var size: Int { files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) } }

    /// In the order things happened. A half line at the end of the file, from a crash, is left out.
    func events() -> [Event] {
        let data = (try? Data(contentsOf: url.appendingPathComponent("events.jsonl"))) ?? Data()
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? Self.decoder.decode(Event.self, from: $0) }
            .sorted { $0.at < $1.at }
    }

    /// Measured with the words of the language it was held in.
    var answered: [Answered] { Answered.measure(events(), asking: used?.spoken?.cues ?? language.cues) }
}
