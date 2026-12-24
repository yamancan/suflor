import AppKit
import SwiftUI

/// The window of the caption: there while he is in a call and somebody has spoken.
final class CaptionWindow {
    private let m: Model, panel: NSPanel, places: NSPanel, screen: () -> NSScreen?
    private let map = NSHostingView(rootView: Places(frames: [], near: 0))
    /// Where he took hold of it: the mouse, the window and the size then.
    private var hold: (mouse: NSPoint, frame: NSRect, size: CGSize)?
    private var settings: Settings { m.settings }
    private var isShown: Bool { m.running && !m.hidden && settings.showsCaption && m.talk.hasLines }

    init(_ m: Model, screen: @escaping () -> NSScreen?, make: (NSView) -> NSPanel) {
        (self.m, self.screen) = (m, screen)
        let host = FirstClickHost(rootView: Caption(talk: m.talk, settings: m.settings))
        host.sizingOptions = []
        panel = make(host)
        panel.hasShadow = true
        places = make(map)
        places.ignoresMouseEvents = true
        host.rootView.onMove = { [weak self] in self?.move($0) }
        host.rootView.onPull = { [weak self] in self?.pull($0, $1) }
        whenever { [unowned self] in
            [isShown ? 1 : 0, m.settings.captionSize.width, m.settings.captionSize.height]
        } changes: { [weak self] _ in
            self?.place()
        }
        whenever {
            m.settings.side
        } changes: { [weak self] _ in
            self?.place()
        }
    }

    func place() {
        guard let screen = screen() else { return panel.orderOut(nil) }
        if !isShown {  // hidden in the middle of a move
            hold = nil
            places.orderOut(nil)
        }
        if hold == nil || !places.isVisible { panel.setFrame(settings.side.frame(settings.captionSize, in: screen.visibleFrame), display: true) }
        if panel.isVisible != isShown { isShown ? panel.orderFrontRegardless() : panel.orderOut(nil) }
    }

    private func take() -> (mouse: NSPoint, frame: NSRect, size: CGSize) {
        let now = hold ?? (NSEvent.mouseLocation, panel.frame, settings.captionSize)
        hold = now
        return now
    }
    private func move(_ isHeld: Bool) {
        guard let screen = screen() else { return }
        let free = screen.visibleFrame, mouse = NSEvent.mouseLocation, near = Side.nearest(mouse.x, in: free)
        guard isHeld else {
            guard hold != nil else { return }
            hold = nil
            places.orderOut(nil)
            settings.side = near
            return place()
        }
        let from = take(), whole = screen.frame
        panel.setFrameOrigin(NSPoint(x: from.frame.minX + mouse.x - from.mouse.x, y: from.frame.minY + mouse.y - from.mouse.y))
        let frames = Side.allCases.map { side in
            let frame = side.frame(settings.size(side), in: free)
            return CGRect(x: frame.minX - whole.minX, y: whole.maxY - frame.maxY, width: frame.width, height: frame.height)
        }
        map.rootView = Places(frames: frames, near: Side.allCases.firstIndex(of: near)!)
        places.setFrame(whole, display: true)
        if !places.isVisible {
            places.orderFrontRegardless()
            panel.orderFrontRegardless()
        }
    }
    private func pull(_ corner: Corner, _ isHeld: Bool) {
        let from = take(), mouse = NSEvent.mouseLocation
        settings.captionSize = settings.side.pulled(
            from.size, by: CGSize(width: mouse.x - from.mouse.x, height: mouse.y - from.mouse.y), corner)
        if !isHeld { hold = nil }
    }
}
