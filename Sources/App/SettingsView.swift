import ServiceManagement
import SwiftUI

/// The panel as he wants it, at once on the real panel too.
struct SettingsView: View {
    let m: Model
    @Bindable var settings: Settings
    @State private var opensItself = false

    /// The keys that App registers.
    private var shortcuts: [(String, String)] {
        [
            (tr("Previous question, next question"), "⌥ ←  →"),
            (tr("Line before, next line"), "⌥ ↑  ↓"),
            (tr("Hide or show the transcript, during a call"), "⌘ ⇧ T"),
            (tr("Hide or show everything"), "⌥ esc"),
        ]
    }

    /// The model of whoever answers now.
    private func writer(_ job: Job) -> String {
        let name = API.name(job, API.Sources.shared.ready.first ?? settings.asksFirst)
        return job == .writing ? tr("\(name) (recommended)") : tr("\(name), larger and slower")
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.translates) {
                    Text(tr("Translate the other side"))
                    Text(tr("Off: you see the words as they are spoken, a little sooner."))
                }
            } header: {
                Text(tr("Language"))
            } footer: {
                Text(tr("The language of a meeting and the one you read are written in its brief."))
            }
            Section(tr("Appearance")) {
                Picker(tr("Answer"), selection: $settings.mode) { ForEach(Mode.allCases, id: \.self) { Text($0.name).tag($0) } }
                    .pickerStyle(.segmented)
                Picker(tr("Theme"), selection: $settings.theme) { ForEach(Theme.allCases, id: \.self) { Text($0.name).tag($0) } }
                    .pickerStyle(.segmented)
                LabeledContent(tr("Size")) {
                    Stepper(settings.scale.formatted(.percent.precision(.fractionLength(0)).locale(english))) {
                        settings.resize(0.1)
                    } onDecrement: {
                        settings.resize(-0.1)
                    }
                }
            }
            Section {
                ForEach(Keys.Service.allCases, id: \.self) { KeyField(service: $0) }
            } header: {
                Text(tr("Connections"))
            } footer: {
                Text(
                    tr(
                        "Best with both: ElevenLabs hears, OpenRouter answers. OpenRouter alone is enough. ElevenLabs alone needs Claude or Codex below. Your keys stay in this Mac's Keychain."
                    ))
            }
            Section {
                Picker(tr("Asked first"), selection: $settings.asksFirst) {
                    ForEach(API.Source.allCases, id: \.self) { Text($0 == .openRouter ? tr("OpenRouter (recommended)") : $0.name).tag($0) }
                }
                Picker(tr("Writes new answers"), selection: $settings.writer) {
                    ForEach([Job.writing, .thinking], id: \.self) { Text(writer($0)).tag($0) }
                }
                ForEach([API.Source.claude, .codex], id: \.self) { ProgramRow(source: $0) }
            } header: {
                Text(tr("Answers"))
            } footer: {
                Text(tr("Whoever fails is replaced by the next one. Claude and Codex answer on your own plan, signed in as in your terminal."))
            }
            Section(tr("Helpers")) {
                Toggle(
                    isOn: Binding {
                        opensItself
                    } set: { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        opensItself = SMAppService.mainApp.status == .enabled
                    }
                ) {
                    Text(tr("Open Suflör when the Mac starts"))
                    Text(tr("It can only ask which meeting this is while it is open."))
                }
                .onAppear { opensItself = SMAppService.mainApp.status == .enabled }
                Toggle(isOn: $settings.keepsCalls) {
                    Text(tr("Keep the text of my calls"))
                    Text(tr("It is kept on this Mac, and the AI service reads it for the report."))
                }
                Toggle(tr("Remind me of a point I forgot"), isOn: $settings.reminds)
                Toggle(
                    isOn: Binding {
                        m.aiOn
                    } set: {
                        if $0 != m.aiOn { m.toggleAI() }
                    }
                ) {
                    Text(tr("AI"))
                    Text(tr("When off, only your prepared answers appear. No translation, no answers to new questions."))
                }
            }
            Section(tr("Shortcuts")) {
                ForEach(shortcuts, id: \.0) { what, keys in LabeledContent(what, value: keys) }
            }
            Section {
                Button(tr("Back to the first settings")) {
                    settings.reset()
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// `claude` or `codex` on this Mac, and whether it can go on.
private struct ProgramRow: View {
    let source: API.Source
    var body: some View {
        let state = API.Sources.shared.programs[source], failed = API.Sources.shared.failed[source]
        LabeledContent {
            switch state {
            case .signedIn:
                Image(systemName: failed == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(
                    failed == nil ? .green : .orange)
            case nil: ProgressView().controlSize(.small)
            default: Image(systemName: "minus.circle").foregroundStyle(.secondary)
            }
        } label: {
            Text(source.name)
            switch state {
            case .signedIn: Text(failed?.why ?? tr("Signed in"))
            case .signedOut: Text(tr("Not signed in. Open your terminal and type \(source.rawValue)."))
            case .missing: Text(tr("Not on this Mac"))
            case nil: Text(tr("Looking for it…"))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One key: pasted, kept and tried in one step. A button to forget it.
struct KeyField: View {
    let service: Keys.Service
    @State private var typed = ""
    @State private var state = ""
    @State private var isKnown = false
    @State private var isBad = false
    /// What went wrong when it was last asked for an answer.
    private var failed: String? { service == .openRouter && isKnown ? API.Sources.shared.failed[.openRouter]?.why : nil }

    var body: some View {
        let isBad = isBad || failed != nil, state = failed ?? state
        LabeledContent {
            HStack {
                if isKnown, typed.isEmpty {
                    Image(systemName: isBad ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(isBad ? .orange : .green)
                        .accessibilityLabel(isBad ? state : tr("Key saved"))
                }
                SecureField("", text: $typed, prompt: Text(isKnown ? tr("Saved") : tr("Paste your key"))).frame(maxWidth: 220).onSubmit(save)
                    .onChange(of: typed) { old, new in if new.count > old.count + 10 { save() } }  // pasted
                if !typed.isEmpty {
                    Button(tr("Save"), action: save)
                } else if isKnown {
                    Button(tr("Remove"), action: remove)
                } else {
                    Link(tr("Get one"), destination: service.page)
                }
            }
        } label: {
            Text(service.name)
            Text(state.isEmpty ? service.use : state)
        }
        .onAppear {
            isKnown = !Keys.get(service).isEmpty
            if isKnown, !isCheck { Task { @MainActor in await test("") } }
        }
    }

    private func save() {
        guard !typed.isBlank else { return }
        let isKept = Keys.set(typed, for: service)
        if service == .openRouter { API.Sources.shared.failed[.openRouter] = nil }
        (typed, isKnown) = ("", true)
        state = tr("Trying…")
        Task { @MainActor in await test(isKept ? tr("Works") : tr("Works, but the Keychain did not keep it. Enter it again next time.")) }
    }
    @MainActor private func test(_ good: String) async {
        let trouble = await service.trouble()
        (isBad, state) = (trouble != nil, trouble ?? good)
    }
    private func remove() {
        Keys.set("", for: service)
        (isKnown, isBad, state) = (false, false, "")
    }
}

extension Keys.Service {
    /// Asks the service itself whether the key works. Nil when it does.
    func trouble() async -> String? {
        // Questions that cost nothing and that only a valid key is answered.
        let (address, header) =
            switch self {
            case .elevenLabs: ("https://api.elevenlabs.io/v1/models", "xi-api-key")
            case .openRouter: ("https://openrouter.ai/api/v1/key", "Authorization")
            }
        var request = URLRequest(url: URL(string: address)!)
        request.setValue((self == .elevenLabs ? "" : "Bearer ") + Keys.get(self), forHTTPHeaderField: header)
        guard let (_, response) = try? await CloudEar.web.data(for: request) else { return tr("Could not connect.") }
        return (response as? HTTPURLResponse)?.statusCode == 200 ? nil : tr("The key is not valid.")
    }
}
