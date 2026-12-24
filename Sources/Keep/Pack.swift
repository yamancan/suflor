import Foundation

// What the app knows during a call. All of it comes from the brief in use; the code knows nobody.

/// A prepared answer.
struct Entry: Codable, Equatable {
    /// Its tag for the AI.
    let id, title: String
    let sec: Int
    let variants: [String]
    let answer: String
    let keys: [String]
    /// He has not prepared it: nothing to show, but it is known what is asked.
    var isOpen: Bool { answer.isEmpty }
}
extension Entry {
    static let empty = Entry(id: "", title: "", sec: 0, variants: [], answer: "", keys: [])
    /// Two questions in one: both answers, one after the other.
    func followed(by next: Entry) -> Entry {
        Entry(id: id + "+" + next.id, title: title, sec: sec + next.sec, variants: [], answer: answer + "\n" + next.answer, keys: keys + next.keys)
    }
}

extension [Entry] {
    func leading(with first: Entry) -> [Entry] { [first] + filter { $0.id != first.id } }
}

/// Checks use folders and settings of their own.
#if CHECKS
    let isCheck = args.contains { checks.contains($0) }
#else
    let isCheck = false
#endif
/// The AI is a pretended one in all of them but `--measure`.
let isPretended = isCheck && !args.contains("--measure")

func resource(_ name: String) -> URL {
    Bundle.main.resourceURL!.appendingPathComponent(name)
}
func log(_ s: String) {
    FileHandle.standardError.write(Data((String(format: "%.3f ", Date().timeIntervalSince1970) + s + "\n").utf8))
}

/// The brief in use, read together and changed together. Everything else asks here, see `Model.reload`.
struct Current {
    let brief: Brief?, language: Language, native: Native
    /// The names that may be spoken, and what is written instead.
    let names: [String], misheard: [String: String]

    static var now: Current {
        get { InUse.shared.now }
        set { InUse.shared.now = newValue }
    }
    @Observable fileprivate final class InUse {
        static let shared = InUse()
        var now = Current(Briefs.shared[Store.chosen])
    }
    init(_ brief: Brief?) {
        self.brief = brief
        native = Native(code: brief?.native ?? "en")
        let code = brief?.language ?? "en"
        language = Language.of(code, Words.kept(code), for: native.code)
        (names, misheard) = brief?.terms ?? ([], [:])
    }
}
var language: Language { Current.now.language }
var native: Native { Current.now.native }
var names: [String] { Current.now.names }
var misheard: [String: String] { Current.now.misheard }
var person: String { Current.now.person }
var otherSide: String { Current.now.otherSide }
var role: String { Current.now.role }
extension Current {
    /// Who he is, who he meets, and about what. They go into every instruction, so an address in them is taken out here.
    var person: String { brief.flatMap { $0.person.isEmpty ? nil : discreet($0.person) } ?? "the user" }
    var otherSide: String { brief.map { discreet($0.with) } ?? "the other side" }
    var role: String { discreet(brief?.role ?? "") }
    var heard: String { misheard.map { "\($0.key) is \($0.value)" }.sorted().joined(separator: ", ") }
}

extension Words {
    private static func file(_ code: String) -> URL { Store.home.appendingPathComponent("words/\(code).json") }
    static func kept(_ code: String) -> Words? { try? JSONDecoder().decode(Words.self, from: Data(contentsOf: file(code))) }
    /// The AI writes them once for every language; until then the AI alone finds the questions.
    static func fetch(_ code: String) async -> Bool {
        guard code != "en", kept(code) == nil else { return false }
        let name = Language.name(code)
        guard let reply = try? await API.once(.writing, Prompt.words(name), name, patience: 60),
            let from = reply.firstIndex(of: "{"), let to = reply.lastIndex(of: "}"), from < to,
            let words = try? JSONDecoder().decode(Words.self, from: Data(reply[from...to].utf8)), !words.ask.isEmpty
        else { return false }
        try? FileManager.default.createDirectory(at: file(code).deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? JSONEncoder().encode(words).write(to: file(code), options: .atomic)) != nil
    }
}
