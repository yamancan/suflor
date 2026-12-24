import SwiftUI

/// How much help he wants with an answer, from little to much.
enum Mode: String, CaseIterable, Codable {
    case subtitles  // only what the other side says, translated
    case points  // a few cues, he uses his own words
    case script  // the whole text, line by line

    var name: String {
        switch self {
        case .points: tr("Points")
        case .script: tr("Full text")
        case .subtitles: tr("Translation only")
        }
    }
}

/// Light, dark or like the Mac.
enum Theme: String, CaseIterable {
    case dark, light, system
    var name: String { self == .dark ? tr("Dark") : self == .light ? tr("Light") : tr("Like the Mac") }
    var isLight: Bool {
        self == .light || self == .system && NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
    }
}

/// Everything he can change himself. Kept between starts, except the sound recording, which is always off at the start.
@Observable final class Settings {
    static let shared = Settings()
    private let store: UserDefaults

    var mode: Mode { didSet { store.set(mode.rawValue, forKey: "mode") } }
    /// 1 is the usual size, 12 pt answers.
    var scale: Double { didSet { store.set(scale, forKey: "scale") } }
    /// What the other side says, in the language he reads. Off: the words themselves, as they are spoken.
    var translates: Bool { didSet { store.set(translates, forKey: "translates") } }
    var theme: Theme { didSet { store.set(theme.rawValue, forKey: "theme") } }
    /// The words of every call, by themselves. Off until he has decided.
    var keepsCalls: Bool { didSet { store.set(keepsCalls, forKey: "keepsCalls") } }
    /// Of a point he has left out.
    var reminds: Bool { didSet { store.set(reminds, forKey: "tips") } }
    /// Who is asked first. Whoever comes after it still goes on when it fails.
    var asksFirst: API.Source { didSet { store.set(asksFirst.rawValue, forKey: "asksFirst") } }
    /// Which model writes the answers nobody prepared: the usual one, or the one for thinking. The quick one was
    /// measured too: it is the slowest to begin.
    var writer: Job { didSet { store.set(writer.rawValue, forKey: "writer") } }
    var asksAI: Bool { didSet { store.set(asksAI, forKey: "ai") } }
    var showsCaption: Bool { didSet { store.set(showsCaption, forKey: "caption") } }
    /// Where the caption is, how large it is there, and its letters: 1 is the usual size.
    var side: Side { didSet { store.set(side.rawValue, forKey: "side") } }
    private var sizes: [String: String] { didSet { store.set(sizes, forKey: "captionSizes") } }
    var letters: Double { didSet { store.set(letters, forKey: "letters") } }
    func size(_ side: Side) -> CGSize { sizes[side.rawValue].map(NSSizeFromString).map(side.allowed) ?? side.usual }
    var captionSize: CGSize {
        get { size(side) }
        set { sizes[side.rawValue] = NSStringFromSize(newValue) }
    }
    /// The sound of both sides, for this call.
    var recording = false

    static let scales = 0.8...1.6, letterSizes = 0.7...1.8

    /// Checks pass a store of their own, so they neither read nor change his settings.
    init(_ store: UserDefaults = .standard) {
        self.store = store
        if isCheck { store.removePersistentDomain(forName: "app.suflor.checks") }
        mode = store.string(forKey: "mode").flatMap(Mode.init) ?? .script
        let scale = store.double(forKey: "scale")
        self.scale = Self.scales.contains(scale) ? scale : 1
        keepsCalls = isCheck || store.bool(forKey: "keepsCalls")
        translates = store.object(forKey: "translates") as? Bool ?? true
        reminds = store.object(forKey: "tips") as? Bool ?? true
        theme = store.string(forKey: "theme").flatMap(Theme.init) ?? .dark
        asksAI = store.object(forKey: "ai") as? Bool ?? true
        showsCaption = store.object(forKey: "caption") as? Bool ?? true
        side = store.string(forKey: "side").flatMap(Side.init) ?? .bottom
        sizes = store.dictionary(forKey: "captionSizes") as? [String: String] ?? [:]
        let letters = store.double(forKey: "letters")
        self.letters = Self.letterSizes.contains(letters) ? letters : 1
        asksFirst = store.string(forKey: "asksFirst").flatMap(API.Source.init) ?? .openRouter
        writer = store.string(forKey: "writer").flatMap(Job.init) ?? .writing
    }

    /// More help, or less.
    func help(_ step: Int) {
        let now = Mode.allCases.firstIndex(of: mode)! + step
        if Mode.allCases.indices.contains(now) { mode = Mode.allCases[now] }
    }

    func reset() {
        (mode, scale, theme, translates, reminds) = (.script, 1, .dark, true, true)
        (asksAI, asksFirst, writer, keepsCalls) = (true, .openRouter, .writing, false)
        (showsCaption, side, sizes, letters) = (true, .bottom, [:], 1)
    }

    func enlarge(_ step: Double) {
        letters = min(max(((letters + step) * 10).rounded() / 10, Self.letterSizes.lowerBound), Self.letterSizes.upperBound)
    }
    func resize(_ step: Double) {
        scale = min(max(((scale + step) * 10).rounded() / 10, Self.scales.lowerBound), Self.scales.upperBound)
    }
}
