import Foundation

/// A kind of meeting. Every meeting has what is in agent/meeting: the checklist for his agent and an empty index.md and qa.md.
/// A folder in agent/kinds only adds to it: more for the checklist, more files. The code knows none of them by name.
struct Kind {
    struct Part {
        let file: String, template: String
    }
    let name: String, checklist: String
    /// The meeting first, the questions last.
    let parts: [Part]

    /// The first one adds nothing.
    static let all: [Kind] = {
        let meeting = read("meeting"), kinds = resource("agent/kinds").path
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: kinds)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        return ([("General", [:])] + names.map { ($0, read("kinds/" + $0)) }).map { name, more in
            let texts = meeting.merging(more) { $0 + $1 }
            let place = { (file: String) in file == "index.md" ? 0 : file == "qa.md" ? 2 : 1 }
            let files = texts.keys.filter { $0 != "checklist.md" }.sorted { (place($0), $0) < (place($1), $1) }
            return Kind(name: name, checklist: texts["checklist.md"] ?? "", parts: files.map { Part(file: $0, template: texts[$0]!) })
        }
    }()
    private static func read(_ folder: String) -> [String: String] {
        let home = resource("agent/" + folder), files = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        return files.filter { $0.hasSuffix(".md") }.reduce(into: [:]) {
            $0[$1] = try? String(contentsOf: home.appendingPathComponent($1), encoding: .utf8)
        }
    }
    /// By the name his agent wrote down.
    static func named(_ name: String) -> Kind? { all.first { $0.name.lowercased() == name.lowercased() } ?? all.first }
    /// Every file a brief may have.
    static let files: [String] = all.flatMap(\.parts).reduce(into: []) { if !$0.contains($1.file) { $0.append($1.file) } }
}
