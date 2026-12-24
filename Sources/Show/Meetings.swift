import AVFoundation
import SwiftUI

/// What he has unfolded in the list of meetings, and what he types there.
@Observable final class Shelf {
    /// Under the large meeting. One thing at a time.
    enum Under: Equatable { case nothing, more, deleting, replacing(String), questions }
    var under = Under.nothing
    /// The name of the meeting that is shown large. Nil: the next one.
    var large: String? { didSet { (under, question, problem) = (.nothing, nil, "") } }
    /// The question whose answer is open.
    var question: Int?
    var showsMenu = false
    /// The name whose text he has just copied.
    var copied: String?
    var problem = ""
    /// The call that has just ended: what his agent can learn from it.
    var over: (name: String, lesson: Briefs.Lesson)?

    /// The new brief. He writes: only then the panel takes the keyboard from the app in front.
    var typed = "" { didSet { refused = "" } }
    var refused = ""
    var kind = Kind.all.first?.name ?? ""
    var isTyping = false
    var microphone = AVAuthorizationStatus.authorized

    /// The list opens: the meeting that matters now is the large one.
    func open() {
        large = Briefs.shared.news ?? over?.name
        Briefs.shared.news = nil
        look()
    }
    func close() {
        if let done = over, copied == done.name { over = nil }
        (large, copied, showsMenu, isTyping) = (nil, nil, false, false)
        Briefs.shared.news = nil
    }
    func look() {
        if isCheck { return }
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        API.Sources.shared.look()
    }
}

extension Brief {
    private var parts: [String] {
        let name = title.isEmpty ? name : title
        // His agent has written a whole sentence: then whom he meets stands in a line of its own.
        if !title.isEmpty, !title.contains(","), let other = facts["with"] { return [other, title] }
        return name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    }
    /// "Northquay, Shift Manager" is a meeting with Northquay about a Shift Manager.
    var who: String { parts.first ?? name }
    var about: String { parts.count > 1 ? parts[1] : "" }
    var day: String? {
        guard let time else { return nil }
        let calendar = Calendar.current
        return calendar.isDateInToday(time)
            ? tr("Today") : calendar.isDateInTomorrow(time) ? tr("Tomorrow") : time.formatted(.dateTime.month(.abbreviated).day().locale(english))
    }
    /// The day, and the hour as it is written in the brief.
    var moment: String? {
        guard let day, let time, !isWholeDay else { return day }
        let hour = Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: .current, calendar: .current
        )
        return day + ", " + time.formatted(hour)
    }
}

/// All meetings, in the notch: the large one with the one thing to do next, the others a line each. The same list asks which meeting a call is.
struct Meetings: View {
    let m: Model
    let briefs: Briefs
    @Bindable var shelf: Shelf
    /// As tall as the panel may become.
    let room: CGFloat
    @Environment(\.panelScale) private var k
    @FocusState private var isFocused: Bool

    private var asks: Bool { m.choosing && !m.listOpen }
    private var isLive: Bool { m.running && !asks }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if shelf.showsMenu, !asks { menu }
            if !isLive { needs }
            if asks { question }
            AtMost(height: rowsRoom) {
                ScrollViewReader { scroll in
                    ScrollView(showsIndicators: false) { rows }.scrollBounceBehavior(.basedOnSize)
                        .onChange(of: shelf.large, initial: true) { _, large in scroll.scrollTo(large) }
                }
            }
            .padding(.horizontal, -8 * k)
            if asks {
                HStack(spacing: 8 * k) {
                    if hasAI { wide(tr("Without a brief")) { m.begin(with: "") } }
                    wide(m.running ? tr("Stay with this one") : tr("Not now")) { m.decline() }
                }
                .padding(.top, 10 * k)
            } else if isLive {
                words(tr("Another meeting")) { m.choose() }.padding(.horizontal, -8 * k).padding(.top, 6 * k)
            } else {
                new
            }
        }
        .padding(.horizontal, 20 * k).padding(.top, 2 * k).padding(.bottom, 12 * k)
    }

    /// What is left for the rows when everything else has its place.
    private var rowsRoom: CGFloat {
        min(
            430 * k,
            max(80 * k, room - (140 + (shelf.showsMenu && !asks ? 160 : 0)) * k - (isLive ? 0 : (hasKey && hasAI ? 0 : 44) + (hasSound ? 0 : 44)) * k)
        )
    }

    // MARK: The rows

    private var rows: some View {
        VStack(spacing: 0) {
            if isLive {
                large(Current.now.brief, isFirst: true)
            } else {
                let all = asks ? briefs.likely + briefs.ordered.filter { $0.answered == 0 } : briefs.ordered
                let name = asks ? briefs.likely.first?.name : all.first { $0.name == shelf.large }?.name ?? all.first?.name
                ForEach(Array(all.enumerated()), id: \.element.id) { i, brief in
                    if brief.name == name { large(brief, isFirst: i == 0) } else { line(brief) }
                }
            }
        }
    }

    /// How far a brief is.
    private struct Look { let icon: String, tone: Color, word: String }
    private func look(_ brief: Brief) -> Look {
        if shelf.over?.name == brief.name, !asks { return Look(icon: "clock", tone: Ink.now, word: tr("Call ended")) }
        return switch brief.state {
        case .empty: Look(icon: "circle.dashed", tone: Ink.quiet, word: tr("Agent's turn"))
        case .revise: Look(icon: "exclamationmark.triangle", tone: Ink.amber, word: tr("Format to fix"))
        case .ready: Look(icon: "checkmark.circle", tone: Ink.mint, word: tr("Ready"))
        }
    }

    private func line(_ brief: Brief) -> some View {
        let look = look(brief), canListen = asks && brief.answered > 0, isDim = asks && !canListen
        let name = Text(brief.who).fontWeight(.semibold).foregroundStyle(isDim ? Ink.quiet : Ink.strong)
        let end =
            switch brief.state {
            case .empty: look.word
            case .revise: [tr("To fix"), brief.day].compactMap(\.self).joined(separator: " · ")
            case .ready: brief.day ?? ""
            }
        let content = HStack(spacing: 9 * k) {
            Image(systemName: canListen ? "play.fill" : look.icon).font(.system(size: (canListen ? 10 : 12) * k, weight: .medium))
                .foregroundStyle(canListen ? Ink.now : look.tone).frame(width: 15 * k).accessibilityLabel(canListen ? "" : look.word)
            Text("\(name)  \(brief.about)").font(.system(size: 13 * k)).foregroundStyle(Ink.quiet)
            Spacer(minLength: 0)
            Text(end).font(.system(size: 11 * k)).foregroundStyle(brief.state == .revise ? Ink.amber : Ink.quiet).layoutPriority(1)
        }
        .lineLimit(1).padding(.horizontal, 8 * k).frame(height: 34 * k)
        return Group {
            if isDim {
                content.accessibilityElement(children: .combine)
            } else {
                content.onTap { asks ? m.begin(with: brief.name) : (shelf.large = brief.name) }
                    .accessibilityLabel(asks ? tr("Listen with \(brief.name)") : tr("Show \(brief.name)"))
            }
        }
    }

    /// Nil: he listens without a brief.
    private func large(_ brief: Brief?, isFirst: Bool) -> some View {
        let look = isLive || brief == nil ? Look(icon: "circle.fill", tone: Ink.mint, word: tr("Listening")) : look(brief!)
        let soon = briefs.soon.flatMap { $0.name == brief?.name ? $0 : nil }
        let details = [
            brief?.about, isLive ? nil : soon?.long ?? brief?.moment, brief.flatMap { $0.bytes.isEmpty ? nil : Language.name($0.language) },
        ]
        let note = brief.flatMap(note)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8 * k) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(brief?.who ?? tr("No brief")).font(.system(size: 18 * k, weight: .semibold)).foregroundStyle(Ink.strong)
                    Text(brief == nil ? tr("Nothing prepared") : details.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 12 * k)).foregroundStyle(Ink.quiet)
                }
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                if !asks, !isLive {
                    icon("ellipsis", tr("More"), isOn: shelf.under == .more) { shelf.under = shelf.under == .more ? .nothing : .more }
                        .padding(.trailing, -6 * k)
                }
            }
            if let note {
                Text(note).font(.system(size: 12 * k)).foregroundStyle(Ink.now).fixedSize(horizontal: false, vertical: true).padding(.top, 8 * k)
            }
            if let brief, !asks, !isLive, brief.state == .empty, brief.kind.isEmpty { kinds.padding(.top, 10 * k) }
            HStack(spacing: 7 * k) {
                Image(systemName: look.icon).font(.system(size: (isLive ? 8 : 13) * k, weight: .medium)).frame(width: 15 * k).accessibilityHidden(
                    true)
                Text(look.word).fixedSize()
                if let brief, brief.answered > 0, !asks, shelf.over?.name != brief.name || isLive { count(brief) }
                Spacer(minLength: 0)
                if let brief, !asks, !isLive, brief.state == .empty { words(tr("Paste its reply")) { paste(brief) } }
                action(brief, isSoon: soon != nil)
            }
            .font(.system(size: 12 * k, weight: .semibold)).foregroundStyle(look.tone).frame(minHeight: 30 * k).padding(.top, 10 * k)
            if let brief, !asks { isLive ? AnyView(answers) : AnyView(under(brief)) }
        }
        .padding(.horizontal, 8 * k).padding(.top, 10 * k).padding(.bottom, 12 * k)
        .overlay(alignment: .top) { if !isFirst { Ink.button.frame(height: 1) } }
        .overlay(alignment: .bottom) { Ink.button.frame(height: 1) }
        .padding(.top, isFirst ? 0 : 4 * k).padding(.bottom, 4 * k).id(brief?.name)
    }

    /// One thing he should know now.
    private func note(_ brief: Brief) -> String? {
        if asks || isLive { return nil }
        if !shelf.problem.isEmpty { return shelf.problem }
        if shelf.copied == brief.name {
            return shelf.over?.name == brief.name
                ? tr("Copied. Paste it into your agent, for the next round.") : tr("Copied. Paste it into your agent. This turns Ready by itself.")
        }
        if let over = shelf.over, over.name == brief.name { return over.lesson.summary }
        guard brief.state == .revise else { return nil }
        let all = brief.problems
        return (all.prefix(3) + (all.count > 3 ? [tr("\(all.count - 3) more")] : [])).joined(separator: "\n")
    }

    /// The one thing to do next. Amber when it is his turn.
    @ViewBuilder private func action(_ brief: Brief?, isSoon: Bool) -> some View {
        if isLive {
            pill("stop.fill", tr("Stop")) { m.toggle() }
        } else if let brief {
            let isCopied = shelf.copied == brief.name
            if !asks, let over = shelf.over, over.name == brief.name {
                pill("doc.on.doc", isCopied ? tr("Copy again") : tr("Copy what was really asked"), isAmber: !isCopied) {
                    copy(over.lesson.text, brief)
                }
            } else if asks || brief.state == .ready {
                pill("play.fill", tr("Listen"), isAmber: asks || isSoon) { m.begin(with: brief.name) }
            } else if brief.state == .revise {
                pill("doc.on.doc", isCopied ? tr("Copy again") : tr("Copy for my agent"), isAmber: !isCopied) { copy(briefs.revision(brief), brief) }
            } else {
                pill("doc.on.doc", isCopied ? tr("Copy again") : tr("Copy instruction"), isAmber: !isCopied) { copyInstruction(brief) }
            }
        }
    }

    private func count(_ brief: Brief) -> some View {
        let isOpen = isLive || shelf.under == .questions, all = brief.questions.count
        return HStack(spacing: 4 * k) {
            Text(brief.answered == all ? tr("\(all) answers") : tr("\(brief.answered) of \(all) answered"))
            if !isLive { Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 9 * k, weight: .semibold)) }
        }
        .fontWeight(.medium).foregroundStyle(Ink.quiet).padding(.horizontal, 6 * k).frame(height: 28 * k).fixedSize()
        .onTap { if !isLive { shelf.under = isOpen ? .nothing : .questions } }
    }

    // MARK: Under the large one

    @ViewBuilder private func under(_ brief: Brief) -> some View {
        switch shelf.under {
        case .nothing: EmptyView()
        case .more:
            HStack(spacing: 0) {
                if brief.answered > 0, brief.state == .revise || shelf.over?.name == brief.name {
                    words(brief.state == .revise ? tr("Listen anyway") : tr("Listen again")) { m.begin(with: brief.name) }
                    Spacer(minLength: 0)
                }
                if brief.state != .empty {
                    words(tr("Paste reply")) { paste(brief) }
                    Spacer(minLength: 0)
                    words(tr("Copy instruction")) { copyInstruction(brief) }
                    Spacer(minLength: 0)
                }
                words(tr("Finder")) { NSWorkspace.shared.activateFileViewerSelecting([brief.folder]) }.help(tr("Show in Finder"))
                Spacer(minLength: 0)
                words(tr("Delete")) { shelf.under = .deleting }
            }
            .padding(.horizontal, -8 * k).padding(.top, 8 * k)
        case .deleting:
            sure(tr("Move it to the Trash?"), tr("Move")) {
                attempt { try briefs.delete(brief) }
                if shelf.problem.isEmpty { shelf.large = nil }
            }
        case .replacing(let text): sure(text, tr("Replace")) { paste(brief, anyway: true) }
        case .questions:
            AtMost(height: 160 * k) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(brief.questions.enumerated()), id: \.offset) { i, one in
                            Text(one.title).foregroundStyle(Ink.now).padding(.vertical, 6 * k).frame(maxWidth: .infinity, alignment: .leading)
                                .onTap { shelf.question = shelf.question == i ? nil : i }
                            if shelf.question == i {
                                Text(one.answer.isEmpty ? tr("No answer yet") : one.answer.replacingOccurrences(of: "**", with: ""))
                                    .foregroundStyle(Ink.quiet).padding(.bottom, 8 * k)
                            }
                        }
                    }
                    .font(.system(size: 13 * k)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 8 * k)
        }
    }

    /// During a call: a click brings an answer to the panel.
    private var answers: some View {
        ScrollViewReader { scroll in
            AtMost(height: 330 * k) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(m.entries.enumerated()), id: \.element.id) { i, entry in
                            let isSelected = i == m.listIndex
                            Text(entry.title).font(.system(size: 13 * k, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Ink.strong : Ink.now).padding(.horizontal, 8 * k).row(height: 30 * k)
                                .background(RoundedRectangle(cornerRadius: 8 * k).fill(isSelected ? Ink.button : .clear))
                                .onTap { m.pick(entry) }.id(i)
                        }
                    }
                }
            }
            .onChange(of: m.listIndex) { _, i in scroll.scrollTo(i, anchor: .center) }
        }
        .padding(.horizontal, -8 * k).padding(.top, 8 * k)
    }

    private func sure(_ text: String, _ yes: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 8 * k) {
            Text(text).font(.system(size: 12 * k)).foregroundStyle(Ink.strong).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            pill(nil, tr("Keep")) { shelf.under = .nothing }
            pill(nil, yes, action)
        }
        .padding(.top, 10 * k)
    }

    // MARK: What he does

    private func copy(_ text: String, _ brief: Brief) {
        Briefs.copy(text)
        (shelf.copied, shelf.under, shelf.problem) = (brief.name, .nothing, "")
    }
    private func copyInstruction(_ brief: Brief) { copy(briefs.instruction(brief, kind: brief.kind.isEmpty ? shelf.kind : brief.kind), brief) }
    private func attempt(_ work: () throws -> Void) {
        shelf.under = .nothing
        do {
            try work()
            (shelf.problem, shelf.copied) = ("", nil)
        } catch Briefs.Mistake.fewer(let old, let new) {
            shelf.under = .replacing(Briefs.Mistake.fewer(old, new).localizedDescription)
        } catch { shelf.problem = error.localizedDescription }
    }
    private func paste(_ brief: Brief, anyway: Bool = false) {
        attempt { try briefs.paste(NSPasteboard.general.string(forType: .string) ?? "", into: brief, anyway: anyway) }
    }

    // MARK: A new one

    /// A name is all Suflör asks for. The rest is between him and his agent.
    private var new: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9 * k) {
                Image(systemName: "plus").font(.system(size: 12 * k, weight: .medium)).foregroundStyle(Ink.quiet).frame(width: 15 * k)
                let hint = Text(tr("New brief: who, about what"))
                if shelf.isTyping {
                    TextField("", text: $shelf.typed, prompt: hint.foregroundStyle(Ink.quiet)).textFieldStyle(.plain).foregroundStyle(Ink.strong)
                        .focused($isFocused).onAppear { isFocused = true }.onSubmit(make).onExitCommand { shelf.isTyping = false }
                        .accessibilityLabel(tr("New brief: with whom and about what"))
                } else {
                    (shelf.typed.isEmpty ? hint : Text(shelf.typed)).foregroundStyle(shelf.typed.isEmpty ? Ink.quiet : Ink.strong).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 28 * k).onTap { shelf.isTyping = true }
                }
                if !shelf.typed.isBlank { pill("doc.on.doc", tr("Copy instruction"), isAmber: true, make) }
            }
            .font(.system(size: 13 * k)).frame(minHeight: 38 * k)
            if !shelf.typed.isBlank { kinds.padding(.vertical, 4 * k) }
            if let text = hint {
                Text(text).font(.system(size: 11 * k)).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 24 * k).padding(.top, 2 * k).padding(.bottom, 6 * k)
            }
        }
        .padding(.top, 4 * k)
    }
    /// Which instruction is copied. Written in the brief once his agent has begun.
    @ViewBuilder private var kinds: some View {
        if Kind.all.count > 1 {
            Segments(
                all: Kind.all.map(\.name), name: \.self,
                chosen: Binding {
                    shelf.kind
                } set: {
                    (shelf.kind, shelf.copied) = ($0, nil)
                })
        }
    }
    private var hint: String? {
        if !shelf.typed.isBlank {
            return !shelf.refused.isEmpty ? shelf.refused : tr("Paste it into Claude, Codex or Gemini. It writes the brief.")
        }
        return briefs.all.isEmpty ? tr("Type who you meet. Your own agent writes the brief, and Suflör shows your answers in the call.") : nil
    }
    private func make() {
        guard !shelf.typed.isBlank else { return }
        do {
            let brief = try briefs.make(shelf.typed)
            (shelf.typed, shelf.isTyping, shelf.large) = ("", false, brief.name)
            copyInstruction(brief)
        } catch { shelf.refused = error.localizedDescription }
    }

    // MARK: Above the rows

    private var question: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(briefs.likely.isEmpty ? tr("There is no brief with answers yet.") : tr("Which meeting is this?"))
                .font(.system(size: 14 * k, weight: .semibold)).foregroundStyle(Ink.strong)
            Text(tr("Nothing is heard until you choose.")).font(.system(size: 11 * k)).foregroundStyle(Ink.quiet).opacity(m.running ? 0 : 1)
        }
        .padding(.top, 8 * k).padding(.bottom, 6 * k)
    }

    private var hasKey: Bool { CloudEar.hasKey }
    /// Not known yet counts as yes: it takes a second or two at the start.
    private var hasAI: Bool { API.Sources.shared.programs.isEmpty || !API.Sources.shared.ready.isEmpty }
    private var hasSound: Bool { shelf.microphone == .authorized || asks }
    @ViewBuilder private var needs: some View {
        if !hasKey {
            need(tr("Suflör hears with a key from ElevenLabs or OpenRouter."), tr("Enter a key")) { openDesk(.settings) }
        } else if !hasAI {
            need(tr("To answer: sign in to Claude or Codex in your terminal, or add an OpenRouter key."), tr("Settings")) { openDesk(.settings) }
        }
        if !hasSound {
            let isNew = shelf.microphone == .notDetermined
            need(
                isNew ? tr("macOS asks once whether Suflör may hear you and the call.") : tr("The microphone is not allowed."),
                isNew ? tr("Allow") : tr("Open System Settings")
            ) {
                if !isNew { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) }
                Task { @MainActor in
                    await m.ears.askPermissions()
                    shelf.look()
                }
            }
        }
    }
    private func need(_ text: String, _ act: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 10 * k) {
            Text(Image(systemName: "exclamationmark.triangle")).font(.system(size: 13 * k, weight: .medium)).foregroundStyle(Ink.amber)
                .frame(width: 15 * k).accessibilityHidden(true)
            Text(text).font(.system(size: 12 * k)).foregroundStyle(Ink.now).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            pill(nil, act, isAmber: true, action)
        }
        .frame(minHeight: 44 * k)
    }

    /// How the call looks, and the other pages.
    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            Segments(
                all: Mode.allCases, name: \.name,
                chosen: Binding {
                    m.settings.mode
                } set: {
                    m.settings.mode = $0
                }
            )
            .padding(.bottom, 6 * k)
            if language.translated || !m.running {
                Switch(name: tr("Translate the other side"), isOn: m.settings.translates) { m.settings.translates.toggle() }
            }
            Switch(name: tr("Record sound"), isOn: m.settings.recording) { m.settings.recording.toggle() }
            HStack(spacing: 0) {
                words(tr("Calls"), tone: Ink.now) { openDesk(.sessions) }
                Spacer(minLength: 0)
                words(tr("Settings"), tone: Ink.now) { openDesk(.settings) }
                Spacer(minLength: 0)
                words(tr("Hide"), tone: Ink.now) { (m.listOpen, m.hidden) = (false, true) }
                    .help(tr("Hide. Click the notch or press ⌥esc to bring it back"))
                Spacer(minLength: 0)
                words(tr("Quit"), tone: Ink.now) { m.quit() }
                Spacer(minLength: 0)
                icon("textformat.size.smaller", tr("Smaller text")) { m.settings.resize(-0.1) }
                icon("textformat.size.larger", tr("Larger text")) { m.settings.resize(0.1) }
            }
            .padding(.horizontal, -8 * k).padding(.top, 4 * k)
        }
        .padding(.top, 8 * k).padding(.bottom, 10 * k).overlay(alignment: .bottom) { Ink.button.frame(height: 1) }.padding(.bottom, 6 * k)
    }
    private func openDesk(_ tab: Desk.Tab) {
        if asks { m.decline() }
        m.listOpen = false
        (NSApp.delegate as? App)?.desk.open(tab)
    }

    // MARK: Buttons

    private func pill(_ icon: String?, _ text: String, isAmber: Bool = false, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 7 * k) {
            if let icon { Image(systemName: icon).font(.system(size: 11 * k, weight: .semibold)) }
            Text(text)
        }
        .font(.system(size: 12 * k, weight: .semibold)).foregroundStyle(isAmber ? Ink.onPill : Ink.now).fixedSize()
        .padding(.horizontal, 14 * k).frame(height: 30 * k).background(Capsule().fill(isAmber ? Ink.pill : Ink.button)).onTap(action)
    }
    private func wide(_ text: String, _ action: @escaping () -> Void) -> some View {
        Text(text).font(.system(size: 12 * k, weight: .semibold)).foregroundStyle(Ink.now).frame(maxWidth: .infinity).frame(height: 30 * k)
            .background(Capsule().fill(Ink.button)).onTap(action)
    }
    private func words(_ text: String, tone: Color = Ink.quiet, _ action: @escaping () -> Void) -> some View {
        Text(text).font(.system(size: 12 * k, weight: .medium)).foregroundStyle(tone).fixedSize().padding(.horizontal, 8 * k).frame(height: 28 * k)
            .onTap(action)
    }
    private func icon(_ name: String, _ label: String, isOn: Bool = false, _ action: @escaping () -> Void) -> some View {
        Image(systemName: name).font(.system(size: 12 * k, weight: .semibold)).foregroundStyle(isOn ? Ink.strong : Ink.quiet)
            .frame(width: 28 * k, height: 28 * k).onTap(action).help(label).accessibilityLabel(label)
    }
}

/// One of a few.
private struct Segments<Value: Hashable>: View {
    let all: [Value], name: KeyPath<Value, String>
    @Binding var chosen: Value
    @Environment(\.panelScale) private var k

    var body: some View {
        HStack(spacing: 0) {
            ForEach(all, id: \.self) { one in
                let isOn = one == chosen
                Text(one[keyPath: name]).foregroundStyle(isOn ? Ink.strong : Ink.quiet).frame(maxWidth: .infinity).frame(height: 28 * k)
                    .background(RoundedRectangle(cornerRadius: 8 * k).fill(isOn ? Ink.track : .clear))
                    .onTap { chosen = one }.accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .font(.system(size: 12 * k, weight: .semibold)).lineLimit(1)
        .padding(2 * k).background(RoundedRectangle(cornerRadius: 10 * k).fill(Ink.button))
    }
}

/// The switch of macOS turns grey in a panel that is not the active window.
private struct Switch: View {
    let name: String, isOn: Bool, flip: () -> Void
    @Environment(\.panelScale) private var k

    var body: some View {
        HStack(spacing: 8 * k) {
            Text(name).foregroundStyle(Ink.now)
            Spacer(minLength: 0)
            Text(isOn ? tr("On") : tr("Off")).foregroundStyle(Ink.quiet)
            Capsule().fill(isOn ? Ink.mint : Ink.track).frame(width: 28 * k, height: 16 * k)
                .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(isOn ? Ink.paper : Ink.strong).padding(2 * k) }
        }
        .font(.system(size: 12 * k, weight: .medium)).frame(height: 30 * k).onTap(flip)
        .accessibilityLabel(name).accessibilityValue(isOn ? tr("On") : tr("Off"))
    }
}

/// As tall as what is in it, up to a limit. For a list that scrolls only when it is long.
private struct AtMost: Layout {
    let height: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? size.width, height: min(size.height, height))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
