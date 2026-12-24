import Foundation

/// Where he is with a call: is Suflör listening, is there a call, does it ask which brief? A plain value. Whatever happens goes in as one
/// of the functions below and what has to be done comes out, so all of it can be checked without a call.
struct Call: Equatable {
    /// The meeting he chose the brief for.
    enum Meeting: Equatable {
        case ahead  // he started before the call: it stays on without one
        case on
        case over  // its call has ended: the next one is another meeting and is not heard before he has chosen again
    }
    enum State: Equatable {
        case quiet(refused: Bool)  // refused: this call is not asked about again
        case hearing(Meeting)
        case resuming(Meeting)  // it broke off and starts again by itself in a moment
    }
    /// Another app has the microphone: that is how a call is noticed.
    enum Phone: Equatable {
        case free(since: Date)
        case busy(since: Date)
        /// Perhaps the call is over, perhaps the browser only changes the headphones.
        case letGo(since: Date, at: Date)
    }
    enum Question: Equatable { case none, byCall, byHand }
    enum Effect: Equatable {
        case ask, withdraw, stop
        case goesOn(since: Date), ended  // for whoever keeps the call
    }

    private(set) var state = State.quiet(refused: false)
    private(set) var phone = Phone.free(since: .distantPast)
    private(set) var question = Question.none
    /// A moment of dictation is no call.
    var asksAfter = 5.0
    /// The end of a call counts after so many seconds.
    static let believes = 5.0
    /// Without a call for this long nothing is heard any more, unless he started without one.
    static let sleepsAfter = 120.0

    var isHearing: Bool { if case .hearing = state { true } else { false } }
    var isResuming: Bool { if case .resuming = state { true } else { false } }
    var isAsking: Bool { question != .none }
    /// Since when the call goes on.
    var since: Date? {
        switch phone {
        case .free: nil
        case .busy(let since), .letGo(let since, _): since
        }
    }

    // MARK: What he does

    /// Also in the middle of a call, when it was the wrong brief.
    mutating func choose() { question = .byHand }
    /// He has chosen. It goes on when it was the wrong brief before.
    mutating func begin() {
        question = .none
        if !isHearing { state = .hearing(since == nil ? .ahead : .on) }
    }
    /// Not now. In the middle of a call: the brief stays.
    mutating func refuse() {
        question = .none
        if case .quiet = state { state = .quiet(refused: true) }
    }
    /// Stopped on purpose: the call that goes on does not ask again.
    mutating func stop() { state = .quiet(refused: true) }

    // MARK: What happens

    mutating func breakOff() { if case .hearing(let meeting) = state { state = .resuming(meeting) } }
    mutating func resume() { if case .resuming(let meeting) = state { state = .hearing(meeting) } }
    mutating func giveUp() { state = .quiet(refused: false) }
    /// It has been kept until now: what is said from here on belongs to the next piece.
    mutating func cut(at now: Date) {
        switch phone {
        case .free: break
        case .busy: phone = .busy(since: now)
        case .letGo(_, let at): phone = .letGo(since: now, at: at)
        }
    }

    /// Every two seconds. `plays`: the app of the call still makes a sound, so he is only muted. `isBusy`: something is still being kept.
    /// `wasAsked`: a question came lately. He may be muted for long; after the call it is only a video.
    mutating func look(inUse: Bool, plays: @autoclosure () -> Bool = false, isBusy: Bool = false, wasAsked: Bool = false, at now: Date) -> Effect? {
        if isResuming { return nil }
        guard case .hearing(let meeting) = state else { return lookWhileQuiet(inUse, now) }
        if inUse {
            if meeting == .over {
                (state, phone) = (.quiet(refused: false), .busy(since: now))
                return .stop
            }
            let since = since ?? now
            (state, phone) = (.hearing(.on), .busy(since: since))
            return .goesOn(since: since)
        }
        switch phone {
        case .busy(let since):
            phone = .letGo(since: since, at: now)
            return nil
        case .letGo(_, let at):
            guard now.timeIntervalSince(at) > Self.believes else { return nil }
            phone = .free(since: at)
        case .free: break
        }
        if meeting == .on, !plays() { state = .hearing(.over) }
        if meeting == .over || meeting == .on && !wasAsked, !isBusy, case .free(let at) = phone, now.timeIntervalSince(at) > Self.sleepsAfter {
            state = .quiet(refused: false)
            return .stop
        }
        return .ended
    }

    private mutating func lookWhileQuiet(_ inUse: Bool, _ now: Date) -> Effect? {
        if inUse {
            let since = since ?? now
            phone = .busy(since: since)
            guard state == .quiet(refused: false), !isAsking, now.timeIntervalSince(since) >= asksAfter else { return nil }
            question = .byCall
            return .ask
        }
        if since != nil { phone = .free(since: now) }
        state = .quiet(refused: false)
        guard question == .byCall else { return nil }
        question = .none
        return .withdraw
    }
}
