import Foundation

/// One question on screen and the answer under it.
struct Card {
    let id = UUID()
    /// The AI could not be reached.
    var failed = false
    var question: String
    /// The prepared answer, unless the AI wrote one (`ai`).
    var entry: Entry?
    /// Prepared answers that could also fit, best first.
    var options: [Entry]
    var ai: String?
    var thinking = false
    /// Which of `options` is shown.
    var index = 0
    /// Where he was when it left the screen.
    var leftAt = 0
    /// The cues he has covered, the last one at the end, and when that was.
    var covered: [String] = [], coveredAt = Date.distantPast
    /// Cues he brought back, with the number of words he had said by then.
    var reopened: [String: Int] = [:]

    /// What the AI writes in front of it.
    static let bridge = "BRIDGE:"
    /// He has not prepared this and only he can know it: an honest sentence to begin with, no answer.
    var isBridge: Bool { ai?.hasPrefix(Self.bridge) ?? false }

    var body: String {
        let text = isBridge ? ai!.dropFirst(Self.bridge.count).trimmingCharacters(in: .whitespaces) : ai ?? entry?.answer ?? ""
        return text.replacingOccurrences(of: "*", with: "")
    }

    /// The phrases that bring the answer back: chosen beforehand for prepared answers, marked with ** by the AI otherwise.
    var keys: [String] {
        guard let ai else { return entry?.keys ?? [] }
        return ai.components(separatedBy: "**").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
    }

    mutating func choose(_ entry: Entry) {
        self.entry = entry
        ai = nil
        thinking = false
    }
}
