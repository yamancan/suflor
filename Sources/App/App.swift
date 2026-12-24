import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Buttons react to the first click even though Meet stays the active app.
class FirstClickHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class ClickHost: FirstClickHost<Island> {
    var quickMenu: NSMenu?
    override func rightMouseDown(with event: NSEvent) {
        if let quickMenu { NSMenu.popUpContextMenu(quickMenu, with: event, for: self) }
    }
}

/// Takes the keyboard only while he types a name in it: otherwise every key belongs to the app in front.
final class KeyPanel: NSPanel {
    var isTyping = { false }
    override var canBecomeKey: Bool { isTyping() }
}

/// Sits behind the notch while the panel is hidden: a click brings the panel back, a right click opens the menu.
final class Door: NSView {
    var open: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { open?() }
}

/// The windows, the shortcuts and the menus around the panel.
final class App: NSObject, NSApplicationDelegate {
    let m = Model()
    private(set) lazy var desk = Desk(m)
    private(set) var panel: NSPanel!, door: NSPanel!
    private var caption: CaptionWindow!
    private var icon: NSStatusItem!
    private static var shortcuts: [UInt32: () -> Void] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        Program.tidy()
        makeWindows()
        registerShortcuts()
        watchTheMac()
        API.Sources.shared.look()
        Briefs.shared.watch()
        m.reload()  // it was made before the briefs were read
        if Briefs.shared.likely.isEmpty || !CloudEar.hasKey { m.listOpen = true }  // nothing is heard yet: a call asks first
    }

    /// Back from his terminal, perhaps signed in.
    func applicationWillTerminate(_ notification: Notification) { Program.stopAll() }
    func applicationDidBecomeActive(_ notification: Notification) { API.Sources.shared.look() }

    /// Opening the app again brings a hidden panel back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openBriefs()
        return false
    }

    // MARK: Windows

    /// Looked up every time: monitors come and go.
    private var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private var notch: CGSize {
        guard let screen, screen.safeAreaInsets.top > 0 else { return CGSize(width: 20, height: 28) }
        let beside = (screen.auxiliaryTopLeftArea?.width ?? 0) + (screen.auxiliaryTopRightArea?.width ?? 0)
        return CGSize(width: screen.frame.width - beside, height: max(28, screen.safeAreaInsets.top))
    }

    private func makeWindows() {
        let host = ClickHost(rootView: Island(m: m, notch: notch, window: Island.tall))
        host.sizingOptions = [.intrinsicContentSize]
        panel = makePanel(host)
        (panel as? KeyPanel)?.isTyping = { [m] in m.shelf.isTyping }

        let knob = Door()
        knob.open = { [weak self] in
            _ = self?.m.firstClick()  // so the second click of a double click does not close it again
            self?.m.hidden = false
        }
        door = makePanel(knob)
        caption = CaptionWindow(m, screen: { [unowned self] in screen }, make: makePanel)
        door.backgroundColor = NSColor.black.withAlphaComponent(0.02)  // fully clear would let clicks through
        door.ignoresMouseEvents = false

        host.quickMenu = makeMenu()
        knob.menu = makeMenu()
        icon = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)  // always there, so a hidden panel can be shown or quit
        icon.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Suflör")
        icon.menu = makeMenu()

        whenever { [m] in
            [
                m.settings.scale, m.hidden ? 1 : 0, m.running ? 1 : 0, m.card != nil || m.pending != nil || m.listOpen && m.running ? 1 : 0,
                !m.history.isEmpty && m.recorder.session != nil ? 1 : 0,
            ]
        } changes: { [weak self] _ in
            self?.placeWindows()
        }
        whenever { [m] in
            m.shelf.isTyping
        } changes: { [weak self] in
            $0 ? self?.panel.makeKey() : self?.giveKeysBack()
        }
        // While he types, here or in the other window, the arrows are his.
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                if name == NSWindow.didResignKeyNotification, note.object as? NSWindow === self?.panel { self?.m.shelf.isTyping = false }
                DispatchQueue.main.async { self?.placeWindows() }
            }
        }
        NSApp.mainMenu = editMenu()
        placeWindows()
        panel.orderFrontRegardless()
    }

    /// Above everything, on every desktop, never the active app, and left out of screenshots and shared screens.
    private func makePanel(_ content: NSView) -> NSPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.sharingType = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentView = content
        return panel
    }

    /// A panel in front keeps the keyboard until it leaves the screen, so it leaves for a moment.
    private func giveKeysBack() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        if !m.hidden { panel.orderFrontRegardless() }
    }

    /// The panel keeps one size, only its drawing changes: resizing a window on every word would make it flicker.
    private func placeWindows() {
        guard let screen else { return }  // the lid is closed and nothing is connected
        let notch = notch
        func top(_ size: CGSize) -> NSRect {
            NSRect(
                x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        }
        let scale = m.settings.scale
        // A large size ends at the edge of the screen, above the Dock.
        let height = min(Island.tall * scale, screen.frame.maxY - screen.visibleFrame.minY)
        if let host = panel.contentView as? ClickHost, host.rootView.window != height { host.rootView.window = height }
        if let host = panel.contentView as? ClickHost, host.rootView.notch != notch { host.rootView.notch = notch }
        let frame = top(CGSize(width: Island.width(scale, notch), height: height))
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if panel.isVisible == m.hidden { m.hidden ? panel.orderOut(nil) : panel.orderFrontRegardless() }

        let isFree = !m.hidden && !desk.isInUse && !panel.isKeyWindow, hasContent = m.card != nil || m.pending != nil || m.listOpen && m.running
        // The way back stays open for the whole call, also after an answer has left the screen.
        hold([kVK_LeftArrow], isFree && (hasContent || !m.history.isEmpty && m.recorder.session != nil))
        hold([kVK_RightArrow, kVK_UpArrow, kVK_DownArrow], isFree && hasContent)

        hold([kVK_ANSI_T], isFree && m.running)

        caption.place()
        door.setFrame(top(notch), display: true)
        let needsDoor = m.hidden && screen.safeAreaInsets.top > 0  // without a notch there is nothing to click on
        if door.isVisible != needsDoor { needsDoor ? door.orderFrontRegardless() : door.orderOut(nil) }
    }

    // MARK: Shortcuts

    private static var held: [Int: EventHotKeyRef] = [:]
    private static let signature: OSType = 0x5355_4652

    /// With ⌥: sideways is the question, up and down is the line. ⌘⇧T is the transcript. Everything else is a click.
    private func registerShortcuts() {
        App.shortcuts = [
            UInt32(kVK_LeftArrow): m.back, UInt32(kVK_RightArrow): m.forward,
            UInt32(kVK_UpArrow): { self.m.move(-1) }, UInt32(kVK_DownArrow): { self.m.move(1) },
            UInt32(kVK_Escape): { self.m.hidden.toggle() }, UInt32(kVK_ANSI_T): { self.m.settings.showsCaption.toggle() },
        ]
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &id)
                App.shortcuts[id.id]?()
                return noErr
            }, 1, &pressed, nil, nil)
        _ = register(kVK_Escape)
        // Tried once at the start, so that the report can say whether another app has them.
        let all = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_ANSI_T]
        hold(all, true)
        hold(all, false)
    }

    private func register(_ key: Int) -> EventHotKeyRef? {
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(key), UInt32(key == kVK_ANSI_T ? cmdKey | shiftKey : optionKey), EventHotKeyID(signature: Self.signature, id: UInt32(key)),
            GetApplicationEventTarget(), 0,
            &reference)
        if status != noErr {
            m.hotkeys = false  // another app has it
            log("hotkey \(key) failed \(status)")
        }
        return reference
    }

    /// ⌥ with an arrow moves by a word in every text field, so the arrows are ours only while there is something on the panel.
    /// ⌘⇧T opens a closed tab in a browser, so it is ours only during a call.
    private func hold(_ keys: [Int], _ on: Bool) {
        for key in keys where on == (App.held[key] == nil) {
            if on { App.held[key] = register(key) } else { UnregisterEventHotKey(App.held.removeValue(forKey: key)!) }
        }
    }

    // MARK: The Mac changes

    private func watchTheMac() {
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.m.talk.scrolled = Date()
            return event
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.placeWindows() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
            [weak self] _ in self?.m.ears.recover()
        }
        // Headphones changed, or a call switched them to a lower sample rate: listen to the new output.
        var output = outputSignature()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            let now = outputSignature()
            if now == output { return }
            output = now
            log("output \(now)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.m.ears.changeOutput() }
        }
    }
}

// MARK: - Menu

extension App: NSMenuDelegate {
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }

    /// Without it ⌘V does nothing in the text fields of the desk.
    private func editMenu() -> NSMenu {
        let edit = NSMenu(title: tr("Edit"))
        edit.addItem(withTitle: tr("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Select all"), action: #selector(NSText.selectAll), keyEquivalent: "a")
        edit.addItem(withTitle: tr("Close window"), action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let bar = NSMenu()
        let own = NSMenu()  // macOS shows the first one under the name of the app
        own.addItem(withTitle: tr("Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        own.addItem(.separator())
        own.addItem(withTitle: tr("Quit Suflör"), action: #selector(quit), keyEquivalent: "q").target = self
        bar.addItem(withTitle: "Suflör", action: nil, keyEquivalent: "").submenu = own
        bar.addItem(withTitle: tr("Edit"), action: nil, keyEquivalent: "").submenu = edit
        return bar
    }

    /// Written anew each time it opens, because the titles say what a click will do.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let items: [(String, Selector)] = [
            (m.hidden ? tr("Show panel  ⌥esc") : tr("Hide panel  ⌥esc"), #selector(toggleHidden)),
            (m.settings.showsCaption ? tr("Hide transcript  ⌘⇧T") : tr("Show transcript  ⌘⇧T"), #selector(toggleCaption)),
            (m.running ? tr("Stop listening") : tr("Start listening…"), #selector(toggleRunning)),
            (tr("Meeting briefs…"), #selector(openBriefs)),
            (tr("Calls…"), #selector(openCalls)),
            (tr("Settings…"), #selector(openSettings)),
            (m.settings.recording ? tr("Stop recording sound") : tr("Record sound too"), #selector(toggleRecording)),
            (m.aiOn ? tr("Turn AI off") : tr("Turn AI on"), #selector(toggleAI)),
            (tr("Quit Suflör"), #selector(quit)),
        ]
        for (title, action) in items { menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self }
    }

    @objc func toggleHidden() { m.hidden.toggle() }
    @objc func toggleCaption() { m.settings.showsCaption.toggle() }
    @objc func toggleRunning() { m.toggle() }
    @objc func toggleRecording() { m.settings.recording.toggle() }
    @objc func openBriefs() { (m.hidden, m.listOpen) = (false, true) }
    @objc func openCalls() { desk.open(.sessions) }
    @objc func openSettings() { desk.open(.settings) }
    @objc func toggleAI() { m.toggleAI() }
    @objc func quit() { m.quit() }
}
