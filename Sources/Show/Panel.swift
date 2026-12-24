import SwiftUI

extension Color {
    init(_ hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// Every colour of the panel, dark and light. All text has a contrast of at least 5:1.
enum Ink {
    static let mint = both(0x6EE7B7, 0x06604A)  // it hears you, it is going well
    static let amber = both(0xFFC857, 0x7A4A00)  // look here
    static let pill = Color(0xFFC857), onPill = Color(0x1B1400)
    static let strong = both(0xFFFFFF, 0x0B0D10)
    static let now = both(0xE4E6EA, 0x22272D)
    static let quiet = both(0xA3A9B2, 0x474E57)
    static let dim = both(0x8F96A1, 0x59616B)
    static let track = both(0x3B424C, 0xCFD5DB)
    static let button = both(0x232930, 0xE9EDF0)
    static let paper = both(0x000000, 0xFFFFFF)

    private static func both(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { NSColor(Color($0.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? light : dark)) })
    }
}

/// How large he wants everything. 1 is the usual size.
private struct PanelScale: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    var panelScale: CGFloat {
        get { self[PanelScale.self] }
        set { self[PanelScale.self] = newValue }
    }
}

/// The panel under the notch: a strip with two voice meters, and below it the question, the answer or the list.
struct Island: View {
    let m: Model
    var notch: CGSize
    /// The height of the window in the app, where the window keeps one size and only the drawing changes. Pictures and tests use the real size.
    var window: CGFloat?

    static let tall: CGFloat = 660, textWidth: CGFloat = 372
    /// Of the open panel, and of its window.
    static func width(_ k: CGFloat, _ notch: CGSize) -> CGFloat { max(420 * k, notch.width + 220) }

    private var k: CGFloat { m.settings.scale }
    /// The answer is on the panel, not only what is said.
    private var answers: Bool { m.card != nil && !m.listOpen && m.settings.mode != .subtitles }
    private var lists: Bool { m.choosing || m.listOpen }
    private var open: Bool { m.card != nil || lists }
    /// Nothing to tell: only the notch itself. Without a notch the strip stays, or there would be nothing to click on.
    private var isClosed: Bool { !m.running && !open && m.error.isEmpty && notch.width > 100 }
    private var news: Closed.News? { Closed.News(.shared) }
    private var width: CGFloat {
        if open { return Self.width(k, notch) }
        return isClosed && news == nil ? notch.width : notch.width + 220
    }
    /// The start-up report, with a tick at every part.
    private var allWorks: Bool { m.error.components(separatedBy: "  ").allSatisfy { $0.hasSuffix("✓") } }

    #if CHECKS
        static var drawn = 0
    #endif

    var body: some View {
        #if CHECKS
            let _ = Self.drawn += 1
        #endif
        VStack(alignment: .leading, spacing: 0) {
            // One piece with the notch.
            Group {
                if isClosed { Closed(m: m, notch: notch, news: news) } else { Header(m: m, notch: notch, wide: open, lists: lists) }
            }
            .background(.black).environment(\.colorScheme, .dark)
            if lists {
                Meetings(m: m, briefs: .shared, shelf: m.shelf, room: window ?? Self.tall * k)
            } else if let card = m.card, answers {
                AnswerView(m: m, card: card)
            } else if m.card != nil {
                Waits(m: m)
            } else if !m.error.isEmpty {
                Text(m.error).font(.system(size: 12 * k, weight: .medium)).foregroundStyle(allWorks ? Ink.mint : Ink.amber)
                    .frame(maxWidth: .infinity).padding(.horizontal, 14 * k).padding(.top, 6 * k).padding(.bottom, 14 * k)
            }
        }
        .frame(width: width)
        .environment(\.panelScale, k)
        .background(Ink.paper)
        .clipShape(
            UnevenRoundedRectangle(bottomLeadingRadius: (open ? 22 : 12) * k, bottomTrailingRadius: (open ? 22 : 12) * k, style: .continuous)
        )
        .environment(\.colorScheme, m.settings.theme.isLight ? .light : .dark)
        .fixedSize()
        .frame(width: Self.width(k, notch), height: window, alignment: .top)
    }
}

// MARK: - Shared pieces

extension View {
    /// Makes the whole row clickable, without the look of a button.
    func onTap(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    func row(height: CGFloat) -> some View { lineLimit(1).frame(maxWidth: .infinity, minHeight: height, alignment: .leading) }
}

struct Caution: View {
    @Environment(\.panelScale) private var k
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12 * k, weight: .semibold)).foregroundStyle(Ink.amber) }
}

// MARK: - The strip beside the notch

/// Left the call, right the user's microphone, both held by the notch so they never move. A click closes what is open, or opens the list.
struct Header: View {
    let m: Model
    let notch: CGSize
    let wide: Bool
    /// Over the list of meetings: the sides begin where its text does, and the menu is there.
    let lists: Bool
    @Environment(\.panelScale) private var k

    var body: some View {
        HStack(spacing: 0) {
            call.padding(.leading, lists ? 20 * k : 0).frame(maxWidth: .infinity, alignment: lists ? .leading : .trailing)
            Color.clear.frame(width: notch.width + (lists ? 0 : 28))
            microphone.padding(.leading, lists ? 6 : 0).frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .trailing) {
            if wide, m.canClose {
                Image(systemName: "xmark").font(.system(size: 10 * k, weight: .bold)).foregroundStyle(Ink.quiet).padding(
                    .trailing, (lists ? 20 : 24) * k)
            }
        }
        .lineLimit(1).font(.system(size: 11 * k, weight: .medium)).foregroundStyle(Ink.now)
        .frame(height: notch.height)
        .onTap { if m.firstClick() { m.canClose && !m.needsList ? m.close() : m.toggleList() } }
        .accessibilityLabel(m.card == nil || lists ? tr("Open or close the list of meetings") : tr("Close the answer"))
        .overlay(alignment: .trailing) {
            if m.listOpen {
                Image(systemName: "slider.horizontal.3").font(.system(size: 12 * k, weight: .medium))
                    .foregroundStyle(m.shelf.showsMenu ? Ink.strong : Ink.quiet).frame(width: 28 * k, height: notch.height)
                    .onTap { m.shelf.showsMenu.toggle() }.padding(.trailing, 40 * k).accessibilityLabel(tr("Menu")).help(tr("Menu"))
            }
        }
        .overlay(alignment: .leading) {
            if !m.history.isEmpty, !m.listOpen {
                Image(systemName: "chevron.left").font(.system(size: 10.5 * k, weight: .bold)).foregroundStyle(Ink.now)
                    .frame(width: 34 * k, height: notch.height).padding(.leading, wide ? 12 : 4)
                    .onTap { m.back() }.accessibilityLabel(tr("Back to the previous answer")).help(tr("Previous answer ⌥←"))
            }
        }
    }

    private var call: some View {
        HStack(spacing: 7 * k) {
            if !m.running { Text(tr("Not listening")) }
            if m.running || !lists {
                Meter(
                    icon: "speaker.wave.2.fill", works: m.running && m.ears.heard, loudness: m.ears.loudness, side: \.them, talking: nil,
                    label: !m.running ? tr("Listening stopped") : m.ears.heard ? tr("The other side's voice") : tr("Waiting for sound"))
            }
            if lists { RecordingDot(m: m) }
        }
    }

    private var microphone: some View {
        HStack(spacing: 7 * k) {
            if m.running {
                Meter(
                    icon: m.ears.micOn ? "mic.fill" : "mic.slash.fill", works: m.ears.micOn, loudness: m.ears.loudness, side: \.me,
                    talking: m.talking,
                    label: !m.ears.micOn ? tr("Microphone off") : m.talking ? tr("Hears you") : tr("Microphone on"))
            }
            if !lists {
                if !m.aiOn { Text(tr("My notes")).foregroundStyle(Ink.amber) }
                RecordingDot(m: m)
            }
        }
    }
}

/// The notch while nothing goes on. In the hour before a meeting it says so, and when his agent has finished a brief.
struct Closed: View {
    struct News {
        let who: String, word: String, tone: Color
        init?(_ briefs: Briefs) {
            if let name = briefs.news {
                (who, word, tone) = (briefs[name]?.who ?? name, tr("Ready"), Ink.mint)
            } else if let soon = briefs.soon {
                (who, word, tone) = (briefs[soon.name]?.who ?? soon.name, soon.short, Ink.amber)
            } else {
                return nil
            }
        }
    }
    let m: Model
    let notch: CGSize
    let news: News?
    @Environment(\.panelScale) private var k

    var body: some View {
        HStack(spacing: 0) {
            Text(news?.who ?? "").foregroundStyle(Ink.strong).padding(.leading, 14).frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: notch.width)
            Text(news?.word ?? "").foregroundStyle(news?.tone ?? .clear).padding(.trailing, 14).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1).font(.system(size: 11 * min(k, 1.2), weight: .semibold)).frame(height: notch.height)
        .onTap { if m.firstClick() { m.toggleList() } }.accessibilityLabel(tr("Open or close the list of meetings"))
    }
}

/// Amber when it does not work, green bars that move with the voice.
struct Meter: View {
    let icon: String, works: Bool
    let loudness: Loudness
    let side: KeyPath<Loudness, Float>, talking: Bool?, label: String
    private var level: Float { loudness[keyPath: side] }
    private var active: Bool { talking ?? (level > 0.004) }
    @Environment(\.panelScale) private var k

    var body: some View {
        HStack(spacing: 3 * k) {
            Image(systemName: icon).font(.system(size: 10 * k)).foregroundStyle(!works ? Ink.amber : active ? Ink.mint : Ink.dim)
            if works {
                ForEach(0..<4, id: \.self) { bar in
                    Capsule().fill(active && level > Float(bar) * 0.012 ? Ink.mint : Ink.track)
                        .frame(width: 3 * k, height: (5 + CGFloat(bar) * 2) * k)
                }
            }
        }
        .accessibilityElement().accessibilityLabel(label)
    }
}

/// Translation only: the answer is there and one click away.
private struct Waits: View {
    let m: Model
    @Environment(\.panelScale) private var k

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * k) {
            if !m.error.isEmpty { Caution(m.error).lineLimit(2) }
            if let next = m.pending {
                Text(m.title(next)).font(.system(size: 11 * k, weight: .semibold)).lineLimit(1).foregroundStyle(Ink.onPill)
                    .padding(.horizontal, 12 * k).frame(height: 26 * k).background(Capsule().fill(Ink.pill)).onTap { m.advance() }
            } else {
                Label(tr("Answer"), systemImage: "text.quote").font(.system(size: 11 * k, weight: .semibold)).foregroundStyle(Ink.now)
                    .padding(.horizontal, 12 * k).frame(height: 26 * k).background(Capsule().fill(Ink.button))
                    .onTap { m.settings.help(1) }.help(tr("Show the answer ⌥↓"))
            }
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 24 * k).padding(.top, 6 * k).padding(.bottom, 14 * k)
    }
}

/// What a part of the panel is for, as a picture. The words are there for the mouse and for VoiceOver.
struct Mark: View {
    let icon: String, name: String, color: Color
    @Environment(\.panelScale) private var k
    init(_ icon: String, _ name: String, _ color: Color = Ink.mint) { (self.icon, self.name, self.color) = (icon, name, color) }
    var body: some View {
        Text(Image(systemName: icon)).font(.system(size: 11 * k, weight: .semibold)).foregroundStyle(color).frame(width: 18 * k)
            .help(name).accessibilityLabel(name)
    }
}

/// SwiftUI's own hover sleeps while another app is the active one, and during a call that is always so.
struct Hover: NSViewRepresentable {
    let change: (Bool) -> Void
    final class Area: NSView {
        var change: ((Bool) -> Void)?
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { change?(true) }
        override func mouseExited(with event: NSEvent) { change?(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.change = change }
}

// MARK: - The answer

/// The words to say, and what he left out.
struct AnswerView: View {
    let m: Model
    let card: Card
    @Environment(\.panelScale) private var k

    private var lines: [String] { sentences(card.body) }
    /// The line he is on. An answer that is still being written can be shorter than that for a moment.
    private var at: Int { min(m.line, max(0, lines.count - 1)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8 * k) {
                Mark(
                    card.isBridge ? "person.fill.questionmark" : card.ai != nil ? "sparkles" : "text.quote",
                    card.isBridge ? tr("Not prepared: an honest start") : card.ai != nil ? tr("Answer, written by AI") : tr("Answer"),
                    card.ai == nil ? Ink.mint : Ink.amber)
                if card.ai != nil { Text("AI").font(.system(size: 10.5 * k, weight: .bold)).foregroundStyle(Ink.amber).accessibilityHidden(true) }
                asked
            }
            .padding(.bottom, 8 * k)
            if card.body.isEmpty { options } else { script }
            progress.padding(.top, 10 * k).opacity(card.body.isEmpty ? 0 : 1)  // nothing to read yet
            Divider().overlay(Ink.track).padding(.top, 10 * k).padding(.bottom, 7 * k)
            HStack(alignment: .center, spacing: 9 * k) {
                Mark(
                    !m.tip.isEmpty ? "exclamationmark.bubble.fill" : m.pending != nil ? "arrow.right.circle.fill" : "lightbulb.fill",
                    tr("Missing points"))
                footer
            }
            .frame(height: 38 * k)
        }
        .frame(width: Island.textWidth * k, alignment: .leading)
        .padding(.horizontal, 24 * k).padding(.top, 8 * k).padding(.bottom, 14 * k)
    }

    /// What the question asks for, so that no half of it is forgotten. They come a moment after the answer; their room is kept.
    private var asked: some View {
        HStack(spacing: 6 * k) {
            if m.asked(card).isEmpty { Text(m.title(card)).foregroundStyle(Ink.now).truncationMode(.tail) }  // which question this answers
            ForEach(m.asked(card), id: \.self) { point in
                Text(point).foregroundStyle(Ink.strong).truncationMode(.tail)
                    .padding(.horizontal, 9 * k).frame(height: 20 * k).background(Capsule().fill(Ink.button))
            }
        }
        .font(.system(size: 10.5 * k, weight: .semibold)).row(height: 20 * k).frame(height: 20 * k)
        .accessibilityElement(children: .combine).accessibilityLabel(tr("Asked: ") + m.asked(card).joined(separator: ", "))
    }

    /// The AI is still deciding, or could not be reached: the nearest prepared answers to choose from.
    private var options: some View {
        VStack(alignment: .leading, spacing: 0) {
            if card.failed { Caution(tr("The AI could not be reached. Your closest prepared answers:")) }
            ForEach(Array(card.options.enumerated()), id: \.element.id) { i, entry in
                Text(entry.title).font(.system(size: 13 * k, weight: i == card.index ? .semibold : .regular))
                    .foregroundStyle(i == card.index && !card.thinking ? Ink.strong : Ink.dim)
                    .row(height: 28 * k).onTap { m.pick(entry) }
            }
            if card.options.isEmpty && !card.thinking {
                Text(tr("No prepared answer. Click the notch to open the list.")).font(.system(size: 13 * k)).foregroundStyle(Ink.dim)
            }
        }
        .frame(minHeight: 84 * k, alignment: .top)
    }

    private var script: some View {
        let text = ScriptText(scale: k)
        // Cues, unless there are none yet or this is a hint: then the text itself. Both take the same room, so changing between them does not move the rest.
        return Group { if usesCues { CueView(m: m, scale: k) } else { fiveLines(text) } }
            .frame(width: text.width, height: max(text.room(lines, card.keys), CueView.height * k), alignment: .top).clipped()
    }
    private var usesCues: Bool { m.settings.mode == .points && !m.cues.isEmpty && !card.isBridge }

    /// Five lines: the one he is on in the middle, or more after it at the beginning and more before it at the end.
    private func fiveLines(_ text: ScriptText) -> some View {
        VStack(alignment: .leading, spacing: text.gap) {
            ForEach(Array(lines.enumerated()).filter { ScriptText.view(at, of: lines.count).contains($0.offset) }, id: \.offset) { i, line in
                let current = i == at
                text.styled(line, card.keys, bright: current, said: current ? m.saidWords : 0)
                    .lineSpacing(text.lineSpacing).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .onTap { m.jump(i) }
            }
        }
        .animation(.easeOut(duration: 0.18), value: at)
    }

    /// One bar a line, or a cue. Amber: this answer is running long.
    private var progress: some View {
        let covered = m.cues.filter(\.covered).count
        let count = max(1, usesCues ? m.cues.count : lines.count)
        return HStack(spacing: 4 * k) {
            ForEach(0..<count, id: \.self) { i in
                let reached = usesCues ? i < covered : i < at || i == at && m.answerStarted != nil
                Capsule().fill(!reached ? Ink.track : m.isLong ? Ink.amber : Ink.mint).frame(height: 3 * k)
            }
        }
        .accessibilityElement().accessibilityLabel(
            m.isLong ? tr("The answer is getting long") : usesCues ? tr("Points said: \(covered) / \(count)") : tr("Sentence \(at + 1) / \(count)"))
    }

    /// One row of fixed height: the waiting question, a problem, a point he left out, or his own words.
    private var footer: some View {
        HStack(spacing: 12 * k) {
            if let next = m.pending, m.running || m.error.isEmpty {
                HStack(spacing: 8 * k) {
                    Text(m.title(next))
                    if m.hotkeys { Text("⌥ →").fixedSize() }
                }
                .font(.system(size: 11 * k, weight: .semibold)).lineLimit(1).foregroundStyle(Ink.onPill)
                .padding(.horizontal, 12 * k).frame(height: 26 * k).background(Capsule().fill(Ink.pill)).frame(height: 34 * k)
                .onTap { m.advance() }.accessibilityLabel(tr("Next question: \(m.title(next))"))
            } else if !m.error.isEmpty {
                Caution(m.error).lineLimit(1)
            } else if !m.tip.isEmpty {
                Text(m.tip).font(.system(size: 11 * k, weight: .semibold)).foregroundStyle(Ink.amber).lineLimit(1)
                    .accessibilityLabel(tr("Missing point: \(m.tip)"))
            } else {
                Image(systemName: m.settings.reminds && m.aiOn ? "ear" : "ear.trianglebadge.exclamationmark").font(.system(size: 11 * k))
                    .foregroundStyle(
                        Ink.dim
                    )
                    .help(m.settings.reminds && m.aiOn ? tr("Listening. It will show here what you left out") : tr("Off"))
                if m.hotkeys { Shortcuts(moves: usesCues ? tr("point") : tr("line")) }
            }
            Spacer(minLength: 0)
            if !card.body.isEmpty, card.options.count > 1 {
                Image(systemName: "arrow.right").font(.system(size: 11 * k, weight: .semibold)).foregroundStyle(Ink.dim)
                    .frame(width: 28 * k, height: 34 * k)
                    .onTap { m.option(1) }.accessibilityLabel(tr("Another answer")).help(tr("Another answer"))
            }
        }
    }
}

/// The keys that work now, small and always in the same place.
private struct Shortcuts: View {
    let moves: String
    @Environment(\.panelScale) private var k
    var body: some View {
        HStack(spacing: 12 * k) {
            Text(verbatim: "⌥ ↑ ↓  \(moves)")
            Text(verbatim: "⌥ ← →  \(tr("question"))")
            Text(verbatim: "⌘ ⇧ T  \(tr("transcript"))")
        }
        .font(.system(size: 10.5 * k, weight: .medium)).foregroundStyle(Ink.dim).fixedSize().accessibilityHidden(true)
    }
}

// MARK: - Text of the answer

/// How a line of an answer looks and how much room it takes. One size for every line, so nothing wraps anew when a line moves up.
struct ScriptText {
    let scale: CGFloat
    /// Small on purpose: larger sizes get in the way.
    var size: CGFloat { 12 * scale }
    var lineSpacing: CGFloat { 2 * scale }
    var gap: CGFloat { 8 * scale }
    var width: CGFloat { Island.textWidth * scale }

    /// The line cut into plain text and key phrases. One phrase a line, unless `all`: when everything stands out, nothing does.
    static func pieces(_ line: String, _ keys: [String], all: Bool = false) -> [(text: String, isKey: Bool)] {
        var found: [Range<String.Index>] = []
        for key in keys.sorted(by: { $0.count > $1.count }) where !key.isEmpty {
            if let range = line.range(of: key), !found.contains(where: { $0.overlaps(range) }) { found.append(range) }
        }
        found.sort { $0.lowerBound < $1.lowerBound }
        if !all, let first = found.first { found = [found.first { String(line[$0]).wordCount <= 4 } ?? first] }

        var pieces: [(text: String, isKey: Bool)] = []
        var end = line.startIndex
        for range in found {
            if end < range.lowerBound { pieces.append((String(line[end..<range.lowerBound]), false)) }
            pieces.append((String(line[range]), true))
            end = range.upperBound
        }
        if end < line.endIndex { pieces.append((String(line[end...]), false)) }
        return pieces
    }

    /// Not `bright`: the next line. The first `said` words step back,
    /// so his eye lands on the next one when he looks away from the camera.
    func styled(_ line: String, _ keys: [String], bright: Bool, said: Int) -> Text {
        var styled = AttributedString()
        for piece in Self.pieces(line, keys) {
            var part = AttributedString(piece.text)
            part.font = .system(size: size, weight: piece.isKey ? .semibold : .regular)
            part.foregroundColor = !bright ? Ink.dim : piece.isKey ? Ink.strong : Ink.now
            styled += part
        }
        if said > 0 { styled[styled.startIndex..<Self.end(ofWord: said, in: styled)].foregroundColor = Ink.quiet }
        return Text(styled)
    }

    /// Counts words the way `Follower.split` does.
    private static func end(ofWord number: Int, in text: AttributedString) -> AttributedString.Index {
        var words = 0
        var inWord = false
        var i = text.startIndex
        while i < text.endIndex {
            let c = text.characters[i]
            let isWord = c.isLetter || c.isNumber || c == "'"
            if inWord, !isWord {
                words += 1
                if words == number { break }
            }
            inWord = isWord
            i = text.characters.index(after: i)
        }
        return i
    }

    /// The lines on screen while he is at one of them.
    static func view(_ at: Int, of count: Int) -> Range<Int> {
        let first = max(0, min(at - 2, count - 5))
        return first..<min(count, first + 5)
    }

    /// Room for the tallest five lines in a row, so the panel keeps its size from the first line to the last.
    func room(_ lines: [String], _ keys: [String]) -> CGFloat {
        let heights = lines.map { height($0, keys) }
        let views = heights.indices.map { Self.view($0, of: heights.count).reduce(-gap) { $0 + heights[$1] + gap } }
        return min(360 * scale, views.max() ?? 0)
    }

    private func height(_ line: String, _ keys: [String]) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let text = NSMutableAttributedString()
        for piece in Self.pieces(line, keys) {
            let font = NSFont.systemFont(ofSize: size, weight: piece.isKey ? .semibold : .regular)
            text.append(NSAttributedString(string: piece.text, attributes: [.font: font, .paragraphStyle: paragraph]))
        }
        let box = CGSize(width: width - 2, height: 9999)
        return ceil(text.boundingRect(with: box, options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 4
    }
}
