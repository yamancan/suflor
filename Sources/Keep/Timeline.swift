import Foundation

/// One thing that happened in a call. The whole conversation is a list of these, and every helper reads the same list.
struct Event: Codable, Identifiable {
    enum Kind: String, Codable {
        case them  // the other side said it
        case me  // the user said it
        case shown  // an answer came on screen: `id` is the prepared one or "AI", `text` the question, `points` its cues
        case covered  // he covered the cue in `text`
        case suggested  // kept calls of an older version have it
        case note  // the app itself: started, paused, mode changed
    }
    var id = UUID()
    let at: Date
    let kind: Kind
    let text: String
    var answer: String?
    var points: [String]?
}

extension Model {
    /// Adds to the conversation, and to the file when this call is being kept. His words get the time he stopped speaking.
    func happened(_ kind: Event.Kind, _ text: String, answer: String? = nil, points: [String]? = nil, at: Date? = nil) {
        var time = at ?? (kind == .me ? ears.me.lastVoice : Date())
        if kind == .them || kind == .me, time.ago > 10 || time.ago < 0 { time = Date() }  // too quiet for the voice meter
        let event = Event(at: time, kind: kind, text: text, answer: answer, points: points)
        // Some things are known a moment late, like the answer that turned out to be the right one.
        timeline.insert(event, at: (timeline.lastIndex { $0.at <= event.at } ?? -1) + 1)
        if timeline.count > 600 { timeline.removeFirst(100) }  // more than an hour of talk
        onHappened?(event)
    }
}
