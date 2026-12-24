import Foundation

/// The words of a language that show what is asked, and what is only noise. For English they are below; the AI writes them for any other.
struct Words: Codable {
    var stop: [String] = [], ask: [String] = [], against: [String] = [], earlier: [String] = [], fillers: [String] = []
    var joins: [String] = [], turns: [String] = []
    var inflects = false
}

/// What changes when the meeting is held in another language. Everything was tuned on English, so its values must stay as they are.
struct Language {
    let code: String
    /// As the prompts call it.
    let name: String
    let locale: String
    /// Not when he reads the language of the meeting anyway.
    let translated: Bool
    /// One word carries what English says in several, and changes its ending.
    let inflects: Bool
    /// What the writer is told about the words the user says.
    let rule: String

    // MARK: Cleaning, as patterns

    let fillers: String
    /// What the recognizer writes in the silence before a sentence.
    let strays: String

    // MARK: Finding the question

    let stop: Set<String>
    let cues: [String]
    /// "Which role interests you least?" is not "Which role interests you most?".
    let twist: Set<String>
    /// Points to something said earlier than the last answer.
    let back: String

    // MARK: Reading

    /// The words that ask, and words too common to be bright on screen.
    let asking: Set<String>, dull: Set<String>
    /// Where one breathes in a long sentence: best places, then good ones.
    let joins: Set<String>, turns: Set<String>

    /// `native`: what he reads.
    static func of(_ code: String?, _ words: Words?, for native: String) -> Language {
        guard let code, code != "en" else { return english(for: native) }
        return other(code, words ?? Words(), for: native)
    }
    static func name(_ code: String) -> String { Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code }
    static func ownName(_ code: String) -> String { Locale(identifier: code).localizedString(forLanguageCode: code)?.capitalized ?? code }
}

extension Language {
    static func english(for native: String) -> Language {
        Language(
            code: "en", name: "English", locale: "en_US", translated: native != "en", inflects: false,
            rule: "ALWAYS ENGLISH, never \(Native(code: native).name).",
            fillers: #"\b(u+h*m+|u+h+|e+r+m*|h+m+|m{2,}|a+h+)\b[,-]*(\.(?!\.))?\s*"#,
            strays: #"^[^A-Za-z0-9]*((you|do|in|the|so|and)?\s*[.,\-]{2,}|(you|do|in)\s*\.)?[^A-Za-z0-9]*"#,
            stop: [
                "a", "an", "the", "of", "to", "in", "on", "at", "for", "and", "or", "is", "are", "was", "were", "be", "do", "did",
                "does",
                "you", "your", "i", "me", "my", "we", "us", "our", "it", "that", "this", "with", "so", "okay", "ok", "well", "um",
                "uh",
                "can", "could", "would", "will", "please", "have", "has", "had", "from", "if", "as", "about", "tell", "just", "maybe",
                "like", "yeah", "right", "great", "thank", "thanks", "let", "now", "there", "some", "little", "bit",
            ],
            cues: [
                "what", "how", "why", "when", "where", "which", "who", "tell me", "describe", "walk me", "talk me", "explain",
                "can you",
                "could you", "would you", "do you", "did you", "have you", "are you", "give me", "any questions", "share",
                "introduce",
            ],
            twist: [
                "not", "never", "dislike", "least", "leave", "left", "fail", "failed", "failure", "wrong", "regret", "current",
                "currently", "admire", "competitors", "worst", "without", "couldn't", "didn't", "wouldn't", "don't",
            ],
            back:
                #"\b(earlier|previously|a (moment|minute|while) ago|at the (start|beginning)|"#
                + #"you(['’]ve| have| had)? (just )?(mentioned|said|told|talked|spoke|described|named|were (saying|telling))|"#
                + #"(go|going|come|coming|get|getting) back to|back to (the|that|your)|"#
                + #"(first|second|last|other) (thing|one|project|product|company|example|answer|story)|remember)\b"#,
            asking: ["what", "how", "why", "when", "where", "which", "who"],
            dull: [
                "time", "way", "lot", "bit", "kind", "thing", "things", "something", "anything", "everything", "someone", "people",
                "one",
                "words", "word", "version", "example", "question", "questions", "moment", "minute", "sort", "point", "part", "couple",
                "guess", "today", "now", "yeah", "okay",
                "want", "need", "think", "get", "make", "made", "does", "tell", "know", "have", "been", "being", "like", "mean",
                "seen",
                "take", "taken", "give", "given", "come", "came", "talk", "asked", "going", "went", "gone", "done", "noticed",
                "mentioned", "discussed", "trying", "tried", "wondering", "started", "start", "using", "used", "look", "looking",
                "feel",
                "said", "says", "keep", "find", "found", "work", "worked", "working", "works", "walk", "hear", "heard", "love",
                "meet",
                "would", "could", "should", "might", "will", "must", "let's", "that's", "what's",
            ],
            joins: ["and", "but", "so", "or"],
            turns: [
                "that", "which", "who", "where", "when", "how", "whether", "from", "before", "because", "without", "with", "what",
            ])
    }

    /// Any other language: `words` are written once by the AI, see `Words.fetch`.
    static func other(_ code: String, _ words: Words, for native: String) -> Language {
        /// Of nothing: a pattern that never fits.
        func any(_ list: [String]) -> String {
            list.allSatisfy(\.isEmpty)
                ? "(?!)"
                : "(" + list.filter { !$0.isEmpty }.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern).joined(separator: "|")
                    + ")"
        }
        let name = Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
        let region = Locale.Language(identifier: Locale.Language(identifier: code).maximalIdentifier).region?.identifier ?? code.uppercased()
        return Language(
            code: code, name: name, locale: "\(code)_\(region)", translated: native != code, inflects: words.inflects,
            rule:
                "ALWAYS \(name.uppercased()), also when the question, FACTS or an example is in another language: natural spoken \(name), "
                + "polite to the other person. Keep product and company names. This is a meeting in \(name).",
            fillers: #"\b"# + any(words.fillers) + #"\b[,-]*(\.(?!\.))?\s*"#, strays: #"^[^\p{L}0-9]*"#,
            stop: Set(words.stop), cues: words.ask, twist: Set(words.against),
            back: #"\b"# + any(words.earlier) + #"\b"#, asking: Set(words.ask), dull: Set(words.stop), joins: Set(words.joins),
            turns: Set(words.turns))
    }
}
