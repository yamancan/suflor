import AppKit
import SwiftUI

/// Invented, like everybody in the checks.
let sampleIndex = """
    # Northquay, Operations Lead
    Kind: Job interview
    With: Northquay
    Role: Candidate for Regional Operations Lead
    People: Marit de Vries, head of operations
    - **Name:** Lucía Ferrer
    Meeting language: English
    My language: Spanish
    Time: 2031-05-08 14:00
    Terms: Northquay (north key, norquay), Rutavia, Kubernetes

    ## Purpose
    First talk with the head of operations. She wants the second one.
    """
let sampleNotes = [
    "cv.md": """
    # My CV
    ## Naranja Freight, night shift lead, 2020 to today
    - Runs the Valencia hub at night, 34 people.
    - Handover board: late departures from 18 to 6 percent in one year, counted by the dispatch system.
    - The routing tool Rutavia was chosen together with the drivers.
    ## Also true
    - Pay: 75,000 to 85,000 euros. Notice period two months.
    """,
    "listing.md": """
    # The job listing
    - Lead a team
    - Own on-time departure
    - Dutch is a plus
    """,
]
let sampleAnswers = """
    # Questions

    ## Can you introduce yourself?
    > Tell me about yourself.
    > Walk me through your background.
    I run the night shift of the Valencia hub, with **34 people**. In 2020 I moved to Naranja Freight. \
    There I introduced a **handover board**, and late departures went from 18 to 6 percent in one year.

    ## Tell me about a time you failed.
    > Describe a mistake you made.
    > What went wrong once?
    I introduced a **new shift plan** without asking the team. Everyone complained for two weeks, so I withdrew it. \
    Then I made it again **with two people** from the shift.

    ## What are your salary expectations?
    > How much do you want to earn?
    > What pay are you looking for?
    I am looking for **75,000 to 85,000 euros** a year. I can start two months after we sign.
    """
@MainActor func sample(_ name: String, index: String = sampleIndex, answers: String = sampleAnswers, notes: [String: String] = [:]) -> Brief {
    let folder = Brief.home.appendingPathComponent(name)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let files = ["index.md": index, "qa.md": answers].merging(sampleNotes) { $1 }.merging(notes) { $1 }
    for (file, text) in files where !text.isEmpty { try! Data(text.utf8).write(to: folder.appendingPathComponent(file)) }
    return Brief(folder)
}

func checkBriefs() {
    if let i = args.firstIndex(of: "--brief"), args.indices.contains(i + 1) {
        let brief = Brief(URL(fileURLWithPath: args[i + 1]))
        print(
            "\(brief.answered) of \(brief.questions.count) answered, \(brief.size) letters, \(brief.language) for \(brief.native), names \(brief.terms.names)"
        )
        brief.problems.forEach { print(" -", $0) }
        exit(0)
    }
    Task { @MainActor in
        let files = FileManager.default, briefs = Briefs.shared
        // Reading
        let good = sample("Northquay")
        report(good.problems.isEmpty && good.answered == 3, "a good brief has no problem \(good.problems)")
        report(
            good.language == "en" && good.native == "es" && good.person == "Lucía Ferrer" && good.time != nil && good.with == "Northquay",
            "who, with whom, when, in which languages")
        report(
            good.terms.names == ["Northquay", "Rutavia", "Kubernetes"] && good.terms.misheard == ["north key": "Northquay", "norquay": "Northquay"],
            "names and how they are misheard")
        report(
            good.entries.map(\.id) == ["can_you_introduce_yourself", "tell_me_about_a_time_you_failed", "what_are_your_salary_expectations"],
            "tags made of the question")
        report(
            good.entries[0].keys == ["34 people", "handover board"] && !good.entries[0].answer.contains("*") && good.entries[0].variants.count == 3,
            "key phrases and other wordings")
        report(
            ["Spanish", "Español", "es", "spanish"].allSatisfy { Brief.code($0) == "es" } && Brief.code("Klingonish") == nil,
            "a language by any of its names")
        report(
            good.knowledge.contains("Rutavia was chosen") && good.knowledge.contains("34 people") && good.knowledge.contains("second one"),
            "the AI knows all the files")
        // Refusing
        func says(_ brief: Brief, _ word: String) -> Bool { brief.problems.contains { $0.contains(word) } }
        let open = sample("open", answers: sampleAnswers + "\n## Why us?\n> a\n> b\nTBD\n")
        report(
            open.answered == 3 && open.questions.count == 4 && open.state == .ready, "TBD is no answer, and what is missing is not for Suflör to say")
        report(
            says(sample("large", notes: ["cv.md": String(repeating: "Lots of notes. ", count: 4200)]), "cv.md alone has"),
            "too long: says which file and how much")
        report(
            says(sample("key", notes: ["cv.md": "token sk-abcdefghijklmnopqrstuvwx"]), "password or a key")
                && !sample("key", notes: ["cv.md": "token sk-abcdefghijklmnopqrstuvwx"]).problems.joined().contains("abcdef"),
            "a key is noticed and not repeated")
        report(
            says(sample("mail", notes: ["cv.md": "Write to lucia@example.org"]), "e-mail")
                && !sample("mail", notes: ["cv.md": "Write to lucia@example.org"]).knowledge.contains("example.org"),
            "an address is noticed and never sent")
        report(says(sample("no index", index: ""), "index.md is missing"), "a missing file")
        report(
            says(sample("strange", index: sampleIndex.replacingOccurrences(of: "English", with: "Klingonish")), "Klingonish"), "an unknown language")
        report(says(sample("gap", answers: sampleAnswers + "\n## Why us?\nI saved [X] hours.\n"), "in brackets"), "a gap of the template left open")
        report(
            sample(
                "link", answers: sampleAnswers + "\n## What does it cost?\nIt is on [our page](https://example.org) and <https://example.org/en>.\n"
            ).state == .ready,
            "a link is no gap")
        report(says(sample("no question", answers: "Why us? Because."), "begins with ##"), "questions it cannot find")
        let more = sample("more", notes: ["pricing.md": "# Pricing\nThe pilot costs 900 euros."])
        report(
            more.problems.isEmpty && more.knowledge.contains("900 euros") && more.background == ["pricing.md"] && more.stamp != good.stamp,
            "another Markdown file is background")
        report(
            says(sample("much more", notes: ["pricing.md": String(repeating: "Lots of notes. ", count: 4200)]), "pricing.md alone has"),
            "and counts for the length")
        // Another kind of meeting: no prompt still thinks it is an interview
        let inUse = Current.now,
            pitch = sampleIndex.replacingOccurrences(of: "Job interview", with: "Investor meeting")
                .replacingOccurrences(of: "With: Northquay", with: "With: Northquay, marit@example.org")
        Current.now = Current(
            sample("pitch", index: pitch.replacingOccurrences(of: "Candidate for Regional Operations Lead", with: "Founder raising a first round")))
        let said = [
            Prompt.chatPrompt, Prompt.analystPrompt, Prompt.coachPrompt, Prompt.report(nil), Prompt.words("Spanish"),
            Prompt.writerPrompt(entries: good.entries, facts: ""), Prompt.routerPrompt(entries: good.entries),
        ]
        Current.now = inUse
        let old = said.flatMap {
            $0.matches(of: #/(?i)interview\w*|candidate|recruit\w*|employer|vacancy|\bjobs?\b|\bCV\b/#).map { String($0.output) }
        }
        report(
            old.isEmpty && said.count { $0.contains("Founder raising a first round") } == 4, "every kind of meeting is spoken of as what it is \(old)"
        )
        report(said.contains { $0.contains("Northquay") } && !said.contains { $0.contains("@") }, "an address beside a name goes to no AI")
        let forgot = sample("forgot")
        try! files.removeItem(at: forgot.folder.appendingPathComponent("qa.md"))
        report(Brief(forgot.folder).state == .revise && says(Brief(forgot.folder), "qa.md is missing"), "the agent forgot qa.md: it is said")
        let early = try! briefs.make("early")
        try! Data("x".utf8).write(to: early.folder.appendingPathComponent("cv.pdf"))
        report(Brief(early.folder).state == .empty, "his own files lie there before the agent begins: nothing is wrong yet")
        let pdf = sample("pdf")
        try! Data("x".utf8).write(to: pdf.folder.appendingPathComponent("cv.pdf"))
        briefs.look()
        report(briefs["pdf"]?.state == .revise && briefs["pdf"]!.problems[0].contains("cv.pdf"), "only Markdown belongs in a brief")
        report(
            sample(
                "windows", index: sampleIndex.replacingOccurrences(of: "\n", with: "\r\n"),
                answers: sampleAnswers.replacingOccurrences(of: "\n", with: "\r\n")
            ).problems.isEmpty, "saved on Windows")
        let secret = Store.home.appendingPathComponent("secret.txt"), linked = sample("linked", notes: ["cv.md": ""])
        try! Data("private words".utf8).write(to: secret)
        try? files.removeItem(at: linked.folder.appendingPathComponent("cv.md"))
        try! files.createSymbolicLink(at: linked.folder.appendingPathComponent("cv.md"), withDestinationURL: secret)
        report(!Brief(linked.folder).knowledge.contains("private words"), "a link out of the folder is not followed")
        try! files.createSymbolicLink(at: Brief.home.appendingPathComponent("outside"), withDestinationURL: good.folder)
        briefs.look()
        report(briefs["outside"] == nil && briefs["Northquay"] != nil, "nor a folder that is a link")
        let mode = { (url: URL) in (try? files.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0 }
        report(mode(good.folder) == 0o700 && mode(good.folder.appendingPathComponent("qa.md")) == 0o600, "nobody else may read it")
        // Making and pasting
        let made = try! briefs.make("  Acme/Corp: Planner ")
        report(made.name == "Acme Corp  Planner" && made.state == .empty, "a name becomes a folder: [\(made.name)]")
        report((try? briefs.make("northquay")) == nil && (try? briefs.make(" / ")) == nil, "a name twice, or none")
        try! briefs.paste("Here it is:\n=== index.md\n```\n\(sampleIndex)\n```\n=== qa.md\n\(sampleAnswers)\n=== ../../evil.md\nx\n", into: made)
        report(
            briefs[made.name]?.answered == 3 && !files.fileExists(atPath: Store.home.appendingPathComponent("evil.md").path),
            "an agent's reply pasted as one block")
        report((try? briefs.paste("hello", into: made)) == nil, "anything else is refused")
        let text = briefs.instruction(good, kind: "Job interview")
        report(
            !text.contains("{{") && text.contains(good.folder.path) && text.contains("THE CHECK")
                && Kind.files.allSatisfy { text.contains("=== \($0)") },
            "the instruction is complete")
        let general = briefs.instruction(good, kind: "General")
        report(
            Kind.all.first?.name == "General" && Kind.all.count > 1 && general.contains("Kind: General")
                && general.contains("=== qa.md")
                && !general.contains("=== cv.md") && !general.contains("=== listing.md") && !general.contains("{{"),
            "a general meeting asks for no CV and no listing")
        report(
            general.contains("what are they to me?") && Kind.all.dropFirst().allSatisfy { $0.checklist.hasPrefix(Kind.all[0].checklist) }
                && general.matches(of: #/(?i)interview|candidate|salary/#).isEmpty,
            "every kind has what every meeting has, and General has nothing of a job interview")
        let letters = sample("russian", notes: ["pricing.md": String(repeating: "Цена ", count: 8000)])
        report(letters.problems.isEmpty && letters.bytes["pricing.md"]! > Brief.most, "letters count, not bytes: every alphabet has the same room")
        let topics = ["price", "team", "delivery", "software", "training", "quality", "safety", "budget", "hiring", "planning"]
        let verbs = ["measure", "improve", "explain", "organise", "defend", "change", "start", "finish", "compare", "teach"]
        let many = topics.flatMap { topic in
            verbs.map { verb in
                "## How do you \(verb) \(topic)?\n> What is your way to \(verb) \(topic) here?\n> Tell me how you \(verb) \(topic) with others.\n"
                    + "> When did you last \(verb) \(topic) yourself?\n**First** " + String(repeating: "I say one more true word. ", count: 13)
            }
        }
        let hundred = sample("hundred", answers: many.joined(separator: "\n\n")), all = Matcher(hundred.entries), begun = Date()
        let found = many.indices.filter { all.clear("So how do you \(verbs[$0 % 10]) \(topics[$0 / 10])?")?.id == hundred.entries[$0].id }.count
        let each = begun.ago * 10
        report(
            hundred.answered == 100 && hundred.problems.isEmpty && found == 100 && each < 50,
            "a hundred full answers: \(hundred.size) letters, \(found) found, \(String(format: "%.1f", each)) ms for each question")
        let working = sample("monday", index: sampleIndex.replacingOccurrences(of: "# Northquay, Operations Lead", with: "# Acme, Budget talk"))
        let wordy = sample("tuesday", index: sampleIndex.replacingOccurrences(of: "# Northquay, Operations Lead", with: "# Price talk with them"))
        report(wordy.who == "Northquay" && wordy.about == "Price talk with them", "a title without a comma: whom he meets comes first")
        report(working.who == "Acme" && working.about == "Budget talk" && working.name == "monday", "a working title: the list shows the real name")
        report(
            !briefs.revision(briefs["key"]!).contains("{{") && briefs.revision(briefs["key"]!).contains("password or a key"),
            "the revision names what is wrong")
        // What the red team found
        report(
            ["English (US)", "British English", "en-GB", "Portuguese (Brazil)", "pt-BR", "Portuguese"].map { Brief.code($0) ?? "-" } == [
                "en", "en", "en", "pt", "pt", "pt",
            ], "a language with its region")
        let pay = [
            "75.000 - 85.000 euros", "90.000 - 110.000 EUR", "120000-150000", "250 000 – 300 000", "75,000 to 85,000", "2019 - 2024",
            "1.200.000 - 1.500.000",
        ]
        report(pay.allSatisfy { discreet($0) == $0 }, "ranges of pay are no phone numbers \(pay.filter { discreet($0) != $0 })")
        report(
            ["+44 7700 900 123", "020 7946 0958", "212-555-0123", "0770 090 01 23"].allSatisfy { discreet($0).isBlank }, "phone numbers still are")
        report(
            [
                "sk-abcdefghijklmnopqrstuvwx", "sk_" + "live_abcdefghijklmnop", "Bearer abcdefghijklmnopqrstuvwx", "password: hunter2",
                "password is hunter2",
                #""password": "hunter2""#,
            ].allSatisfy { ["", "\""].contains(discreet($0)) },
            "a key and a password never go out")
        report(
            [
                "- **Password:** hunter2", #"Password: "hunter2 and more""#, "github_pat_" + "hunter2abcdefghijklmnop",
                "glpat-" + "hunter2-abcdefghijk",
                "AIza" + "hunter2abcdefghijklmnopqrstuvwxyz", "https://me:hunter2@example.org/x",
            ].allSatisfy { !discreet($0).contains("hunter2") && !discreet($0).contains("more") }, "however they are written")
        report(
            sample("tags", answers: "## More about you?\nI ski.\n\n## Same as before?\nYes.\n").entries.allSatisfy { $0.id.hasPrefix("q_") },
            "a question that begins like a sign of the AI is no such sign")
        report(discreet("The password is reset by the user.") == "The password is reset by the user.", "to speak about passwords is allowed")
        report(
            sample("half", answers: sampleAnswers + "\n## Why us?\nTBD: ask about the team\n\n## Why now?\n(no answer yet)\n").answered == 3,
            "half an answer is none")
        report(
            sample("missing", answers: "## Tell me about a mistake.\n> a\n> b\nMissing a deadline taught me **to ask early**.").answered == 1,
            "but an answer may begin with Missing")
        report(
            says(sample("time", index: sampleIndex.replacingOccurrences(of: "14:00", with: "14:00 CET")), "cannot be read"),
            "a time it cannot read is said")
        report(
            sample(
                "list",
                index: sampleIndex.replacingOccurrences(
                    of: "Terms: Northquay (north key, norquay), Rutavia, Kubernetes", with: "Terms:\n- Northquay (north key)\n- Rutavia")
            ).terms.names == ["Northquay", "Rutavia"], "names as a list")
        report(
            sample("digits", answers: "## 1. New plans for 90 days?\n> a\n> b\nI **listen**.\n## New team?\n> a\n> b\nYes, **soon**.").entries.map(
                \.id) == ["1_new_plans_for_90_days", "q_new_team"], "tags the AI can give back")
        for (name, time) in [
            ("old A", "2020-01-01 10:00"), ("old B", "2021-01-01 10:00"), ("later", "2099-01-01"),
            ("today", Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())),
        ] {
            _ = sample(name, index: sampleIndex.replacingOccurrences(of: "2031-05-08 14:00", with: time))
        }
        briefs.look()
        report(
            briefs.likely.first?.name == "today" && briefs.likely.suffix(2).map(\.name) == ["old B", "old A"],
            "today's meeting first, those that are over last")
        let kept = briefs["Northquay"]!, before = kept.stamp
        report(
            Kind.all.allSatisfy { (try? briefs.paste(briefs.instruction(kept, kind: $0.name), into: kept, anyway: true)) == nil }
                && Brief(kept.folder).stamp == before,
            "the instruction pasted by mistake destroys nothing")
        try! briefs.paste("=== qa.md\n\(sampleAnswers)", into: kept)
        report(briefs["Northquay"]?.answered == 3 && briefs["Northquay"]?.person == "Lucía Ferrer", "a second reply with one file leaves the others")
        try! Data("old".utf8).write(to: kept.folder.appendingPathComponent("pricing.md"))
        briefs.look()
        try! briefs.paste("=== Pricing.md\nNew price.", into: briefs["Northquay"]!)
        report(
            briefs["Northquay"]?.bytes["pricing.md"] != nil && briefs["Northquay"]?.bytes["Pricing.md"] == nil,
            "one file, however its name is written")
        checkContents()
        checkLesson()
        await checkList()
        // In a call
        let m = Model()
        m.aiOn = false
        Keys.set("check", for: .elevenLabs)
        m.ears.them.cloud.host = "ws://127.0.0.1:9"
        m.ears.me.cloud.host = "ws://127.0.0.1:9"
        m.recorder.inCall = { false }
        report(briefs.likely.first?.answered ?? 0 > 0 && !briefs.likely.contains { $0.answered == 0 }, "only briefs with answers are offered")
        Store.chosen = "Northquay"
        m.reload()
        report(m.entries.count == 3 && names.contains("Rutavia") && native.code == "es" && person == "Lucía Ferrer", "the chosen brief is in use")
        report(
            m.matcher.clear("Tell me about yourself.")?.id == "can_you_introduce_yourself", "and answers a question in other words")
        m.pick(m.entries[1])
        let shown = m.card?.id
        try! Data((sampleAnswers + "\n## Why do you leave?\n> Why change?\n> Reason for leaving?\nI want **more than one hub**.\n").utf8).write(
            to: good.folder.appendingPathComponent("qa.md"))
        briefs.look()
        try? await Task.sleep(for: .milliseconds(200))
        report(m.entries.count == 4 && m.card?.id == shown, "his agent saves during the call: a new answer, and the card stays")
        Store.chosen = "windows"
        m.reload()
        report(m.card == nil, "another brief: nothing of the old one is left")
        exit(0)
    }
    RunLoop.main.run()
}

/// A meeting of another kind, for the pictures.
private let renewalIndex = """
    # Harbour Line, Contract renewal
    Kind: General
    With: Harbour Line
    Role: The supplier, Naranja Freight
    People: Marit de Vries, head of purchasing
    Name: Lucía Ferrer
    Meeting language: English
    My language: Spanish
    Time: 2031-05-08 10:00
    Terms: Naranja Freight, Harbour Line

    ## Purpose
    Renew the transport contract for two years at the new price.
    """
private let renewalAnswers = """
    # Questions

    ## Why is the price higher this year?
    > What is behind the increase?
    > Why do we pay more now?
    Two things cost more: **fuel and night work**. Together they add **four percent**. The new price is then **fixed for two years**. \
    And you get more for it: late departures went **from 18 to 6 percent** in one year.

    ## What happens when a truck is late?
    > How do you handle delays?
    > Who tells us about a delay?
    You hear it **from us first**, with the new time.
    """

/// `--shot <folder>`: the pages and the panel as pictures, without showing them.
func drawPictures(_ to: String) {
    Task { @MainActor in
        let untitled = sampleIndex.split(separator: "\n", omittingEmptySubsequences: false).dropFirst().joined(separator: "\n")
        try! FileManager.default.createDirectory(at: Brief.home, withIntermediateDirectories: true)
        Briefs.shared.look()
        Keys.set("check", for: .openRouter)
        let m = Model()
        m.aiOn = false
        @MainActor func draw(_ name: String, _ view: some View, _ size: CGSize? = nil, dark: Bool = false) {
            let host = NSHostingView(rootView: AnyView(view))
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size ?? host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date() + 0.4)
            let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: picture)
            try! picture.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: to).appendingPathComponent(name + ".png"))
        }
        API.Sources.shared.look()
        while API.Sources.shared.programs.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        API.Sources.shared.failed[.openRouter] = (Date(), tr("Your account is out of credit or over its limit."))
        draw("settings-credit", SettingsView(m: m, settings: .shared).background(.background), CGSize(width: 820, height: 1050))
        API.Sources.shared.failed = [:]
        draw("settings", SettingsView(m: m, settings: .shared).background(.background), CGSize(width: 820, height: 900))
        let notch = CGSize(width: 200, height: 32), briefs = Briefs.shared
        @MainActor func panel(_ name: String) { draw(name, Island(m: m, notch: notch), dark: true) }
        panel("closed")
        // From the name of a meeting to what was asked in it: the four steps of the README
        m.listOpen = true
        m.shelf.typed = "Harbour Line, Contract renewal"
        panel("step-1")
        m.shelf.typed = ""
        _ = sample("Harbour Line, Contract renewal", index: renewalIndex, answers: renewalAnswers)
        briefs.look()
        m.listOpen = false
        briefs.news = "Harbour Line, Contract renewal"
        panel("step-2")
        briefs.news = nil
        m.choose()
        panel("step-3")
        m.call.refuse()
        (m.shelf.over, m.listOpen) = (("Harbour Line, Contract renewal", Briefs.Lesson(text: "", asked: 9, open: 3)), true)
        panel("step-4")
        m.shelf.over = nil
        _ = sample("Northquay, Job interview", index: untitled.replacingOccurrences(of: "2031-05-08", with: "2031-05-26"))
        _ = sample(
            "Orchard Bank, Investor meeting",
            index: untitled.replacingOccurrences(of: "2031-05-08", with: "2031-05-12").split(separator: "\n").filter {
                !$0.lowercased().contains("my language")
            }.joined(separator: "\n"), answers: sampleAnswers)
        _ = try? Briefs.shared.make("Delta Freight, Project kickoff")
        briefs.look()
        (m.shelf.typed, m.shelf.showsMenu) = ("Acme, Product Manager", true)
        panel("typed")
        (m.shelf.typed, m.shelf.showsMenu, m.shelf.under) = ("", false, .questions)
        m.shelf.question = 1
        panel("questions")
        m.shelf.large = "Orchard Bank, Investor meeting"
        panel("fix")
        m.shelf.under = .more
        panel("more")
        m.shelf.under = .deleting
        panel("delete")
        m.shelf.large = "Delta Freight, Project kickoff"
        m.shelf.copied = m.shelf.large
        panel("copied")
        m.shelf.large = nil
        m.shelf.over = (briefs.ordered[0].name, Briefs.Lesson(text: "", asked: 9, open: 3))
        panel("over")
        m.shelf.over = nil
        m.listOpen = false
        briefs.news = "Harbour Line, Contract renewal"
        panel("news")
        briefs.news = nil
        m.choose()
        panel("choice")
        m.call.refuse()
        for i in 1...7 { _ = sample("Company \(i), Planner", index: untitled, answers: sampleAnswers) }
        briefs.look()
        m.listOpen = true
        panel("ten")
        // The tightest: large, light, without a key, with the menu
        Keys.set("", for: .openRouter)
        (m.settings.scale, m.settings.theme, m.shelf.showsMenu, m.shelf.microphone) = (1.6, .light, true, .notDetermined)
        panel("tight")
        m.settings.theme = .dark
        panel("needs")
        Keys.set("check", for: .elevenLabs)
        (API.Sources.shared.programs, m.shelf.microphone, m.settings.scale) = ([.claude: .signedOut, .codex: .missing], .authorized, 1)
        panel("noai")
        draw("settings-noai", SettingsView(m: m, settings: .shared).background(.background), CGSize(width: 820, height: 900))
        (m.settings.scale, m.settings.theme) = (1.6, .light)
        m.shelf.large = "Orchard Bank, Investor meeting"
        panel("lightfix")
        (m.settings.scale, m.settings.theme) = (1, .dark)
        Keys.set("check", for: .openRouter)
        m.listOpen = false
        Store.chosen = "Harbour Line, Contract renewal"
        m.reload()
        let film = Film(m, notch: notch) { draw($0, $1, $2, dark: true) }
        m.settings.scale = 1.35  // the film shows the whole screen, so everything on it is small
        film.show(width: notch.width, for: 1200)
        // In the middle of a call that is only pretended
        m.call.begin()
        (m.aiOn, m.ears.heard, m.ears.micOn, m.ears.loudness.them) = (true, true, true, 0.03)
        let inSpanish = ["Hola, soy Marit, de Harbour Line.", "Hablemos del nuevo contrato.", "¿Por qué es más alto el precio este año?"]
        m.talk.hear("Hello, I am Marit from Harbour Line.", mine: false, ended: true)
        m.talk.hear("Hello Marit, thank you for your time.", mine: true, ended: true)
        m.talk.hear("Let us talk about the new contract. Why is the price higher this year?", mine: false, ended: true)
        for (piece, translation) in zip(m.talk.turns.filter { $0.kind == .them }.flatMap(\.pieces), inSpanish) {
            m.talk.translations[Talk.key(piece)] = translation
        }
        @MainActor func caption(_ name: String, _ side: Side, letters: Double = 1, size: CGSize? = nil) {
            (m.settings.side, m.settings.letters) = (side, letters)
            draw(name, Caption(talk: m.talk, settings: m.settings), size ?? side.usual, dark: true)
        }
        caption("caption", .bottom)
        caption("caption-right", .right)
        m.settings.captionSize = CGSize(width: 420, height: 330)
        caption("caption-large", .right, letters: 1.4, size: m.settings.captionSize)
        m.settings.side = .left
        m.settings.captionSize = Side.left.least
        caption("caption-least", .left, letters: 1.8, size: Side.left.least)
        m.settings.reset()
        m.settings.scale = 1.35
        caption("caption-film", .bottom, letters: 1.35, size: CGSize(width: 620, height: 104))
        film.show(width: notch.width + 220, for: 1800)
        m.pick(m.entries[0])
        film.show(width: Island.width(m.settings.scale, notch), for: 2600)
        (m.ears.loudness.them, m.ears.loudness.me) = (0, 0.03)
        m.follow("Two things cost more: fuel and night work.", ended: false)
        film.show(width: Island.width(m.settings.scale, notch), for: 1400)
        m.follow("Two things cost more: fuel and night work. Together they add four percent.", ended: false)
        film.show(width: Island.width(m.settings.scale, notch), for: 2600)
        m.settings.scale = 1.6
        panel("large")
        m.tip = "fixed for two years"
        panel("reminder")
        (m.tip, m.settings.scale) = ("", 1)
        panel("answer")
        m.aiOn = false
        m.settings.mode = .points
        panel("points")
        m.show(
            Card(
                question: "Can we start a month later?", options: [],
                ai: "The **night team** is planned from May. Let me check what a later start changes."))
        panel("ai")
        exit(0)
    }
    RunLoop.main.run()
}

/// Which question is certain by its words alone.
@MainActor private func checkContents() {
    // The matcher
    let entries = sample(
        "work", answers: "## How do you work with IT?\n> Do you work with IT?\n> IT and you?\nWell, **every day**.\n" + sampleAnswers.dropFirst(11)
    ).entries
    let matcher = Matcher(entries, Language.of("en", nil, for: "es"))
    report(matcher.clear("How do you work on that?") == nil, "one word in common is not enough")
    report(matcher.clear("How do you work with IT?")?.title == "How do you work with IT?", "the same words are")
    let open = sample("open one", answers: sampleAnswers + "\n## How did you measure late departures?\n> How were late departures counted?\n> b\n")
        .entries
    report(Matcher(open).clear("How did you measure the late departures?")?.isOpen == true, "an open question wins over the answer beside it")
}

/// The list of meetings in the notch.
@MainActor private func checkList() async {
    let briefs = Briefs.shared, m = Model()
    m.aiOn = false
    briefs.look()
    briefs.news = nil  // from the samples before
    let new = try! briefs.make("Acme, Product Manager")
    report(new.who == "Acme" && new.about == "Product Manager", "the typed name says who and about what")
    report(
        briefs.news == nil && briefs.ordered.firstIndex(of: new)! > briefs.ordered.firstIndex { $0.name == "later" }!,
        "nothing to say yet: it comes after the others")
    let format = DateFormatter()
    (format.locale, format.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd HH:mm")
    _ = sample(new.name, index: sampleIndex.replacingOccurrences(of: "2031-05-08 14:00", with: format.string(from: Date() + 600)))
    briefs.look()
    report(
        briefs.news == new.name && briefs.soon?.name == new.name && (9...10).contains(briefs.soon!.minutes),
        "his agent has finished it, and the meeting is near: the notch says so")
    m.toggleList()
    report(m.shelf.large == new.name && briefs.news == nil, "the list opens with the one that was finished")
    m.toggleList()
    // The panel and the keyboard
    m.toggleList()
    let host = ClickHost(rootView: Island(m: m, notch: CGSize(width: 200, height: 32), window: Island.tall))
    let panel = KeyPanel(
        contentRect: NSRect(x: 0, y: 0, width: 688, height: 660), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isTyping = { m.shelf.isTyping }
    panel.contentView = host
    try? await Task.sleep(for: .milliseconds(200))
    let before = panel.canBecomeKey
    m.shelf.isTyping = true
    try? await Task.sleep(for: .milliseconds(300))
    report(!before && panel.canBecomeKey && panel.firstResponder is NSTextView, "the panel takes the keyboard only for the name of a new brief")
    // The call is over
    Store.chosen = "Northquay"
    m.reload()
    m.call.begin()
    m.happened(.them, "Do you ski in the winter?")
    m.stop()
    report(m.shelf.over?.name == "Northquay" && m.shelf.over?.lesson.open == 1, "after the call it knows what was asked, also when nothing was kept")
}

/// What his agent is told after the call.
@MainActor private func checkLesson() {
    let brief = Briefs.shared["Northquay"]!, known = brief.entries[0]
    func asked(_ text: String) -> Answered { Answered(id: UUID(), question: text) }
    let told = Briefs.shared.lesson(
        brief, [(asked("So, welcome. Who are you, then?"), known), (asked(known.variants[1]), known), (asked("Do you ski?"), nil)])
    report(
        told?.text.contains("- Who are you, then?\n  Prepared as: \(known.title)") == true && told?.text.contains("- Do you ski?") == true
            && told?.text.contains(known.variants[1]) == false && told?.text.contains("{{") == false,
        "after a call: what was not prepared, and new wordings")
    report(Briefs.shared.lesson(brief, [(asked(known.title), nil)]) == nil, "a prepared question is prepared, also when nothing was on screen")
    report(Briefs.shared.lesson(brief, [(asked(known.title), known)]) == nil, "nothing new was asked: nothing to copy")
}
