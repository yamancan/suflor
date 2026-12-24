import AppKit
import SwiftUI

/// The ordinary window beside the notch: looking back at calls, settings. Left out of shared screens like the panel.
final class Desk: NSObject {
    enum Tab: Hashable { case sessions, settings }
    /// The page that is open, also changed from outside.
    @Observable final class Page {
        var tab = Tab.sessions
        var session: String?  // the call that is open there
    }
    private let page = Page()
    private var window: NSWindow?
    private let m: Model
    init(_ m: Model) { self.m = m }
    /// He is typing in it: no key may be taken from him.
    var isInUse: Bool { window?.isKeyWindow == true }

    func open(_ tab: Tab) {
        page.tab = tab
        if let window, window.isVisible {  // whatever he was writing there stays
            NSApp.activate()
            return window.makeKeyAndOrderFront(nil)
        }
        let view = NSHostingView(rootView: DeskView(m: m, page: page))
        if window == nil {
            let new = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 820, height: 600), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
            new.title = "Suflör"
            new.isReleasedWhenClosed = false
            new.sharingType = .none
            new.minSize = NSSize(width: 640, height: 440)
            new.center()
            window = new
        }
        window!.contentView = view
        NSApp.activate()
        window!.makeKeyAndOrderFront(nil)
    }
}

struct DeskView: View {
    let m: Model
    @Bindable var page: Desk.Page

    var body: some View {
        TabView(selection: $page.tab) {
            SessionsView(m: m, page: page).tabItem { Label(tr("Calls"), systemImage: "waveform") }.tag(Desk.Tab.sessions)
            SettingsView(m: m, settings: .shared).tabItem { Label(tr("Settings"), systemImage: "slider.horizontal.3") }.tag(Desk.Tab.settings)
        }
        .padding(16)
    }
}
