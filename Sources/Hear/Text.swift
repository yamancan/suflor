import Foundation

/// Live speech has fillers, stutters and misheard names: "um how do you how do you use, uh, ackme" -> "how do you use, Acme".
func tidy(_ s: String) -> String {
    func sub(_ t: String, _ p: String, _ w: String) -> String {
        t.replacingOccurrences(of: p, with: w, options: [.regularExpression, .caseInsensitive])
    }
    var t = sub(s, language.fillers, "")
    t = sub(t, #"\b([\w']+(?:\s+[\w']+){0,3})(?:[\s,.…-]+\1\b)+"#, "$1")
    for (wrong, name) in misheard { t = sub(t, "\\b" + NSRegularExpression.escapedPattern(for: wrong) + "\\b", name) }
    return sub(t, #"\s+"#, " ").trimmingCharacters(in: .whitespaces)
}

/// The words that carry a question while it is still being asked: the asking word and what it is about, not the grammar around it.
func loud(_ s: String) -> [Range<String.Index>] {
    var out: [Range<String.Index>] = [], first = true  // "first": a clause begins here, so "when" asks and does not join
    s.enumerateSubstrings(in: s.startIndex..., options: .byWords) { word, r, _, _ in
        guard let w = word?.lower else { return }
        if r.lowerBound > s.startIndex, s[..<r.lowerBound].last(where: { !$0.isWhitespace }).map({ ".,;:?!–—".contains($0) }) == true { first = true }
        if language.asking.contains(w) {
            if first || language.inflects { out.append(r) }
        } else if !language.dull.contains(w), !language.stop.contains(w), w.count > 3 || w == "ai" || w.first!.isNumber {
            out.append(r)
        }
        if !["so", "and", "but", "or", "well", "curious", "then", "me", "through"].contains(w) { first = false }
    }
    return out
}

/// What is read in one go. A sentence of more than 16 words is cut where one would breathe, so no line on screen is a wall of text.
func sentences(_ s: String) -> [String] {
    var o: [String] = []
    for p in s.split(separator: "\n") {
        let p = String(p)
        p.enumerateSubstrings(in: p.startIndex..., options: .bySentences) { t, _, _, _ in
            if let t = t?.trimmingCharacters(in: .whitespaces), !t.isEmpty { o += breaths(t) }
        }
    }
    return o
}
func breaths(_ t: String) -> [String] {
    let w = t.split(separator: " ").map(String.init)
    guard w.count > 16 else { return [t] }
    var best = (cost: 99.0, at: 0)
    for i in 5...(w.count - 5) {
        let end = w[i - 1].last!
        let next = w[i].lower
        let pause =
            ".?!\"'".contains(end) && w[i].first!.isUppercase
            ? 0.0
            : ",;:".contains(end)
                ? 2.0
                : language.joins.contains(next)
                    ? 4.0
                    : language.turns.contains(next) ? 6.0 : 99
        let cost = pause + 0.7 * abs(Double(i) - Double(w.count) / 2)
        if pause < 99, cost < best.cost { best = (cost, i) }
    }
    guard best.at > 0 else { return [t] }
    return breaths(w[..<best.at].joined(separator: " ")) + breaths(w[best.at...].joined(separator: " "))
}

extension Date {
    /// Seconds since then.
    var ago: TimeInterval { Date().timeIntervalSince(self) }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
    /// Small letters, by the rules of the language of the meeting.
    var lower: String { language.code == "en" ? lowercased() : lowercased(with: Locale(identifier: language.locale)) }
    /// How many words this would be in English: a language with many endings needs fewer.
    var size: Int { language.inflects ? wordCount * 3 / 2 : wordCount }
    var wordCount: Int { split(separator: " ").count }
    /// Case does not matter: the text comes from speech.
    func matches(_ pattern: String) -> Bool { range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
}

/// Calls back on the main thread with the new value, whenever what `value` looks at has changed. For as long as the app runs.
func whenever<T: Equatable>(_ value: @escaping () -> T, changes changed: @escaping (T) -> Void) { look(value, changed, nil) }
private func look<T: Equatable>(_ value: @escaping () -> T, _ changed: @escaping (T) -> Void, _ old: T?) {
    let now = value()
    // Asked for again before anybody is told: telling may change it once more.
    withObservationTracking {
        _ = value()
    } onChange: {
        DispatchQueue.main.async { look(value, changed, now) }
    }
    if let old, old != now { changed(now) }
}

/// Words from a call between two lines "---": a line of its own among them must not end that place.
func oneLine(_ text: String) -> String { text.split(whereSeparator: \.isNewline).joined(separator: " ") }

/// What looks like a password or a key to something.
func withoutSecrets(_ text: String) -> String {
    text.replacingOccurrences(
        of:
            #"\b(sk-[\w-]{16,}|[sr]k_\w{16,}|bearer\s+[\w.~+/-]{20,}|gh[pousr]_\w{20,}|github_pat_\w{20,}|glpat-[\w-]{16,}|A[KS]IA[A-Z0-9]{12,}|AIza[\w-]{30,}|eyJ[\w-]{10,}\.[\w-]+\.[\w-]+|xox[abp]-[\w-]{10,})|"#
            + #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*-----|$)|\b(password|passwd|api[ _-]?key)["'*]*(\s*[:=][\s*]*|\s+is\s+(?=\S*\d))("[^"\n]+"|\S+)|(?<=://)[^\s/:@]+:[^\s/@]+(?=@)"#,
        with: "", options: [.regularExpression, .caseInsensitive])
}
/// Secrets, e-mail addresses and phone numbers never go to the AI service, wherever he wrote them.
func discreet(_ text: String) -> String {
    let date = #"((\d{1,2}[./-]){0,2}(19|20)\d\d(?!\d)([./-]\d{1,2}(?!\d)){0,2})"#
    var clean = withoutSecrets(text).replacingOccurrences(of: #"[\w.+-]+@[\w-]+\.[\w.]+"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"[^\S\n]"#, with: " ", options: .regularExpression)
    let numbers = try! NSRegularExpression(pattern: #"(?<!\w)(?<!\d[,.])[+(]?\d[\d ()./–-]{7,}\d(?!\d|[,.]\d)"#)
    for found in numbers.matches(in: clean, range: NSRange(clean.startIndex..., in: clean)).reversed() {
        let place = Range(found.range, in: clean)!
        // Dates are taken off first; fewer than nine digits, a round amount or a range of two such ("75.000 - 82.500") is no phone number.
        let rest = clean[place].replacingOccurrences(of: "^(\\(?\(date)[ ()./–-]*)+", with: "", options: .regularExpression)
        if rest.count(where: \.isNumber) >= 9, !rest.matches(#"^[1-9]\d{0,2}([ .]\d{3})*[ .]000$"#),
            !rest.matches(#"^[1-9][\d .]*00(\s*[–-]\s*[1-9][\d .]*00)+$"#)
        {
            clean.removeSubrange(place)
        }
    }
    return clean
}

/// The numbers in a text, written in digits or in words: "26", "twenty-six" and "twenty six" are the same.
enum Numbers {
    /// "one" is mostly no number.
    static func all(in text: String, _ code: String = "en") -> Set<String> {
        var found = Set(text.split { !$0.isNumber && $0 != "," && $0 != "." }.map { $0.filter(\.isNumber) }.filter { !$0.isEmpty })
        let spelled = formatter(code), words = Follower.split(text), compounds = compounds(code)
        var known: [String: Bool] = [:], i = 0
        while i < words.count {
            if let number = compounds[words[i]] {
                found.insert(String(number))
                i += 1
                continue
            }
            let isNumber = known[words[i]] ?? (spelled.number(from: words[i]) != nil)
            known[words[i]] = isNumber
            var taken = 1
            if isNumber, !words[i].contains(where: \.isNumber) {
                for count in stride(from: min(5, words.count - i), through: 1, by: -1) {
                    let part = words[i..<i + count]
                    let forms = [part.joined(separator: " "), (part.dropLast(2) + [part.suffix(2).joined(separator: "-")]).joined(separator: " ")]
                    // It reads "twenty six" as 2006: only what it would write in the same words counts.
                    let isSame = { (number: NSNumber) in spelled.string(from: number).map { Follower.split($0) == Array(part) } ?? false }
                    guard let number = forms.lazy.compactMap({ spelled.number(from: $0) }).first(where: isSame) else { continue }
                    if number != 1 { found.insert(number.stringValue) }
                    taken = count
                    break
                }
            }
            i += taken
        }
        return found
    }
    /// German and Italian write a number as one word. The Mac puts invisible hyphens into it and cannot read it without them.
    // Later: up to 2100 and whole thousands, enough for years and results; write a real reader when somebody misses one
    private static func compounds(_ code: String) -> [String: Int] {
        if let known = kept.object(forKey: code as NSString) as? [String: Int] { return known }
        var all: [String: Int] = [:]
        let spelled = formatter(code)
        if spelled.string(from: 34)?.contains("\u{AD}") == true {
            for number in Array(2...2100) + (3...999).map({ $0 * 1000 }) {
                let words = Follower.split((spelled.string(from: number as NSNumber) ?? "").replacingOccurrences(of: "\u{AD}", with: ""))
                if words.count == 1 { all[words[0]] = number }
            }
        }
        kept.setObject(all as NSDictionary, forKey: code as NSString)
        return all
    }
    private static let kept = NSCache<NSString, NSDictionary>()
    private static let formatters = NSCache<NSString, NumberFormatter>()
    private static func formatter(_ code: String) -> NumberFormatter {
        if let known = formatters.object(forKey: code as NSString) { return known }
        let spelled = NumberFormatter()
        spelled.numberStyle = .spellOut
        spelled.locale = Locale(identifier: code)
        formatters.setObject(spelled, forKey: code as NSString)
        return spelled
    }
}
