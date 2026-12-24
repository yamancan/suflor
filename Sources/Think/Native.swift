import Foundation

/// The language he reads fastest. The same rules for every one: the AI knows them all.
struct Native {
    let code: String
    var name: String { Language.name(code) }

    /// How to speak to him, and who is who in a translation.
    var manner: String { "informal address, no forms that assume a man" }
    var people: String {
        #""I" and "we" stay first person and mean the person who is speaking; "you" is the reader, one friend to another: "#
            + #"only the informal "you" and its verb forms (such as tú, du, tu), never the polite one."#
    }
    /// What the points of a question look like.
    var points: String {
        """
        He answers it, never you: you only write the labels, whatever is asked. Examples, in English only here:
        "Tell me about a time you disagreed with an engineer. What happened?" -> Conflict with an engineer | Its outcome
        "What would it cost us, and when could you start?" -> The price | Start date
        "Many customers complain about waiting. What would you do, and how would you know it worked?" -> The waiting | Your solution | Measure of success
        "I saw you talked to a few others, so why us?" -> Why us
        "How do you decide that something is ready?" -> Deciding when it is ready
        "Tell me about yourself." -> Introduce yourself
        Now the real one, and your labels are \(name).
        """
    }
}
