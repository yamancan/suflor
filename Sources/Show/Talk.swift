import SwiftUI

/// The conversation as a chat. It grows with every word and does not wait for silence: only the answers need to know where a question ends.
/// An object of its own, so a new word redraws the chat and not the whole panel.
@Observable final class Talk {
    struct Turn: Identifiable {
        enum Kind { case them, me }
        let id: Int, kind: Kind
        var text: String
        var isOpen: Bool, at = Date()
        /// What is finished, a sentence or two each. These are translated while he is still talking.
        var pieces: [String] = []
        /// What is still being said.
        var rest = ""
    }
    private(set) var turns: [Turn] = []
    var translations: [String: String] = [:]
    /// For each finished piece of the other side, once.
    var onPiece: ((String) -> Void)?
    /// The other side went on in the middle of a sentence.
    var onGrowing: (() -> Void)?

    // MARK: Reading back

    /// He scrolled by hand at this moment.
    var scrolled = Date.distantPast
    /// Following the newest line, or the one he is reading. Kept here, because the chat is drawn anew when the panel changes its shape.
    private(set) var follows = true
    var place: String?
    private var countThen = 0
    private var returned = Date.distantPast
    private var clock: Timer?
    private var count: Int { turns.reduce(0) { $0 + ($1.kind == .me ? 1 : $1.pieces.count) } }
    /// Lines that came while he was reading back.
    var missed: Int { max(0, count - countThen) }
    /// After this long without his hand it goes back to the newest line by itself.
    static let rest = 12.0

    /// Only his hand stops it, not a new line. The wheel runs on for a moment after he came back: that is not his hand.
    func lookBack() {
        guard follows, scrolled.ago < 0.7, returned.ago > 1.2 else { return }
        (follows, countThen) = (false, count)
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            if let self, self.scrolled.ago > Self.rest { self.backToNow() }
        }
    }
    func backToNow() {
        guard !follows else { return }
        clock?.invalidate()
        returned = Date()
        follows = true
    }

    // MARK: The live subtitle

    /// Translation of a sentence that is still being said. What stayed the same since the last time is `sure`.
    private var drafts: [String: (sure: String, guess: String)] = [:]
    struct Live { var id = "", sure = "", guess = "", original = "" }

    private var lines: [(id: String, text: String, isGrowing: Bool)] {
        turns.filter { $0.kind == .them }.suffix(12).flatMap { turn in
            turn.pieces.enumerated().map { ("\(turn.id).\($0.offset)", $0.element, false) }
                + (turn.rest.isEmpty ? [] : [("\(turn.id).\(turn.pieces.count)", turn.rest, true)])
        }.filter { $0.1.wordCount >= 3 }  // "Yeah." does not push the question away
    }
    /// What he says now. Until its first translation is there, the sentence before stays.
    var live: Live {
        let lines = lines
        guard let now = lines.last else { return Live() }
        guard translates else { return Live(id: now.id, sure: now.text) }
        if let done = translation(of: now.text) { return Live(id: now.id, sure: done, original: now.text) }
        if let draft = drafts[now.id] { return Live(id: now.id, sure: draft.sure, guess: draft.guess, original: now.text) }
        let before = lines.dropLast().last.flatMap { line in translation(of: line.text) ?? drafts[line.id].map { $0.sure + $0.guess } }
        return Live(id: now.id, guess: before ?? "", original: now.text)
    }
    /// Something the caption can show.
    var hasLines: Bool { !lines.isEmpty }
    var growing: (id: String, text: String)? { lines.last.flatMap { $0.isGrowing ? ($0.id, $0.text) : nil } }
    func clear() {
        clock?.invalidate()
        (turns, translations, drafts, countThen, follows) = ([], [:], [:], 0, true)
    }
    func draft(_ text: String, for id: String) {
        let old = drafts[id].map { ($0.sure + $0.guess).split(separator: " ") } ?? [], new = text.split(separator: " ")
        let same = zip(old, new).prefix { $0 == $1 }.count
        let sure = new.prefix(same).joined(separator: " "), guess = new.dropFirst(same).joined(separator: " ")
        drafts[id] = (sure, sure.isEmpty || guess.isEmpty ? guess : " " + guess)
    }

    /// `text` is the whole utterance so far.
    func hear(_ text: String, mine: Bool, ended: Bool) {
        guard !text.isEmpty else { return }
        let kind: Turn.Kind = mine ? .me : .them
        let i = turns.lastIndex { $0.kind == kind }.flatMap { turns[$0].isOpen ? $0 : nil } ?? turns.count
        if i == turns.count { turns.append(Turn(id: i, kind: kind, text: "", isOpen: true)) }
        write(text, in: i, ended: ended)
    }

    /// Listening stops: what was still being said, now finished.
    func closeAll() -> [Turn] {
        let open = turns.indices.filter { turns[$0].isOpen }
        for i in open { write(turns[i].text, in: i, ended: true) }
        return open.map { turns[$0] }
    }

    /// The final text came after the utterance was handed over: usually the last word or two.
    func correct(_ text: String, mine: Bool) {
        guard let i = turns.suffix(6).lastIndex(where: { $0.kind == (mine ? .me : .them) }), !turns[i].isOpen, turns[i].at.ago < 3,
            text.wordCount >= turns[i].text.wordCount
        else { return }
        write(text, in: i, ended: true)
    }

    private func write(_ text: String, in i: Int, ended: Bool) {
        var turn = turns[i]
        if turn.text == text, turn.isOpen != ended { return }
        let known = Set(turn.pieces)
        (turn.pieces, turn.rest) = Self.pieces(text, ended: ended)
        turn.text = text
        turn.isOpen = !ended
        turn.at = Date()
        turns[i] = turn
        guard turn.kind == .them else { return }
        turn.pieces.filter { !known.contains($0) }.forEach { onPiece?($0) }
        if !turn.rest.isEmpty { onGrowing?() }
    }

    /// Cut from the start, so a piece stays as it is while the text grows: at the end of a sentence, in a long one at a comma, at last anywhere.
    static func pieces(_ text: String, ended: Bool) -> (done: [String], rest: String) {
        var done: [String] = [], now: [Substring] = []
        let words = text.split(separator: " ")
        for (i, word) in words.enumerated() {
            now.append(word)
            let isLast = i == words.count - 1
            let cut = ".?!".contains(word.last!) && now.count >= 6 || ",;".contains(word.last!) && now.count >= 18 || now.count >= 32
            guard cut && !isLast || isLast && ended else { continue }
            // "Yeah." alone at the end belongs to what came before.
            if isLast, now.count < 4, !done.isEmpty {
                done[done.count - 1] += " " + now.joined(separator: " ")
            } else {
                done.append(now.joined(separator: " "))
            }
            now = []
        }
        return (done, now.joined(separator: " "))
    }

    static func key(_ text: String) -> String { Follower.split(text).joined(separator: " ") }
    func translation(of piece: String) -> String? { translations[Self.key(piece)] }
}

/// What has been said: the user in green. It follows the newest line until he scrolls up, stays where
/// he reads, and comes back by the button, by scrolling down, or by itself. What is being said now is never in here, see LiveLine.
struct Conversation: View {
    let talk: Talk
    @Environment(\.panelScale) private var k
    private struct Line: Identifiable { let id: String, text: String, mine: Bool, isDone: Bool, original: String? }

    private var lines: [Line] {
        let now = talk.live.id
        return talk.turns.flatMap { turn -> [Line] in
            if turn.kind == .me { return [Line(id: "\(turn.id)", text: turn.text, mine: true, isDone: !turn.isOpen, original: nil)] }
            return turn.pieces.enumerated().compactMap { i, piece in
                let id = "\(turn.id).\(i)", translation = translates ? talk.translation(of: piece) : nil
                return id == now
                    ? nil
                    : Line(
                        id: id, text: translation ?? piece, mine: false, isDone: translation != nil || !translates,
                        original: translation == nil ? nil : piece)
            }
        }
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 9 * k) {
                    ForEach(lines) { line in ChatLine(text: line.text, mine: line.mine, isDone: line.isDone, original: line.original) }
                    Color.clear.frame(height: 1).id("end")
                }
                .scrollTargetLayout()
            }
            .defaultScrollAnchor(talk.follows ? .bottom : .top, for: .initialOffset).defaultScrollAnchor(.bottom, for: .alignment)
            .defaultScrollAnchor(talk.follows ? .bottom : nil, for: .sizeChanges)
            // Asked at every step, not only when the end comes into sight: his first move may fall together with a new line.
            .onScrollGeometryChange(for: CGFloat.self) {
                ($0.contentSize.height - $0.contentOffset.y - $0.containerSize.height).rounded()
            } action: { _, below in
                below < 24 ? talk.backToNow() : talk.lookBack()
            }
            .onScrollTargetVisibilityChange(idType: String.self) { if !talk.follows, let first = $0.first { talk.place = first } }
            .onAppear { if !talk.follows, let place = talk.place { DispatchQueue.main.async { scroll.scrollTo(place, anchor: .top) } } }
            .onChange(of: talk.turns.count) { if talk.follows { scroll.scrollTo("end", anchor: .bottom) } }
            .onChange(of: talk.translations.count) { if talk.follows { scroll.scrollTo("end", anchor: .bottom) } }
            .onChange(of: talk.follows) { if talk.follows { scroll.scrollTo("end", anchor: .bottom) } }
            // Half a line at the edge fades out instead of being cut.
            .mask(
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16 * k); Color.black
                }
            )
            .overlay(alignment: .bottom) {
                if !talk.follows {
                    Label(talk.missed > 0 ? tr("Back to now, \(talk.missed) new") : tr("Back to now"), systemImage: "arrow.down")
                        .font(.system(size: 11.5 * k, weight: .semibold)).foregroundStyle(Ink.onPill).lineLimit(1).fixedSize()
                        .padding(.horizontal, 14 * k).frame(height: 30 * k).background(Capsule().fill(Ink.pill)).padding(.bottom, 6 * k)
                        .onTap(talk.backToNow)
                }
            }
        }
    }
}

/// A click on one of the other side's lines shows what was really said, a second click the translation again.
private struct ChatLine: View {
    let text: String, mine: Bool, isDone: Bool, original: String?
    @State private var showsOriginal = false
    @Environment(\.panelScale) private var k
    var body: some View {
        Text(showsOriginal ? original ?? text : text).font(.system(size: 12 * k)).lineSpacing(3 * k)
            .foregroundStyle(mine ? Ink.mint : isDone && !showsOriginal ? Ink.now : Ink.quiet)
            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            .onTap { if original != nil { showsOriginal.toggle() } }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel((mine ? tr("You: ") : tr("Other side: ")) + text)
    }
}

/// The subtitle of this moment, large, always in the same place, also while he reads back. Grey: it can still change. What does not fit
/// goes at the top: the newest words are always there.
struct LiveLine: View {
    let talk: Talk, isShort: Bool
    @Environment(\.panelScale) private var k
    var body: some View {
        ViewThatFits(in: .vertical) {
            words
            Color.clear.overlay(alignment: .bottom) { words.fixedSize(horizontal: false, vertical: true) }.clipped()
        }
        .accessibilityElement().accessibilityLabel(tr("Other side: ") + talk.live.sure + talk.live.guess)
    }
    private var words: some View {
        let live = talk.live
        return VStack(alignment: isShort ? .center : .leading, spacing: 3 * k) {
            Text("\(Text(live.sure).foregroundStyle(Ink.strong))\(Text(live.guess).foregroundStyle(Ink.quiet))")
                .font(.system(size: (isShort ? 17 : 15) * k, weight: .semibold)).lineSpacing(2 * k)
            // The words themselves come first, about half a second after they are spoken.
            if !live.original.isEmpty {
                Text(live.original).font(.system(size: 12 * k)).foregroundStyle(Ink.quiet).lineLimit(isShort ? 1 : 2).truncationMode(.head)
            }
        }
        .multilineTextAlignment(isShort ? .center : .leading).frame(maxWidth: .infinity, alignment: isShort ? .center : .leading)
    }
}

/// How loud both sides are. It changes many times a second, so only the meters watch it.
@Observable final class Loudness {
    var them: Float = 0
    var me: Float = 0
}
