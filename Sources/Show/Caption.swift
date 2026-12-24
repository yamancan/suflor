import SwiftUI

/// Where on the screen the caption is: what the other side says, away from the notch, which belongs to the answer.
enum Side: String, CaseIterable {
    case left, bottom, right

    var least: CGSize { self == .bottom ? CGSize(width: 280, height: 62) : CGSize(width: 220, height: 140) }
    var usual: CGSize { self == .bottom ? CGSize(width: 470, height: 78) : CGSize(width: 290, height: 232) }
    static let most = CGSize(width: 900, height: 560)

    /// `free`: the screen without the menu bar and the Dock. At the bottom there is room below it for the buttons of the call.
    func frame(_ size: CGSize, in free: CGRect) -> CGRect {
        let size = CGSize(width: min(size.width, free.width - 32), height: min(size.height, free.height - 112))
        let x =
            switch self {
            case .left: free.minX + 16
            case .bottom: free.midX - size.width / 2
            case .right: free.maxX - size.width - 16
            }
        return CGRect(origin: CGPoint(x: x, y: self == .bottom ? free.minY + 96 : free.midY - size.height / 2), size: size)
    }
    /// The place he lets go of it for: a third of the screen each.
    static func nearest(_ x: CGFloat, in free: CGRect) -> Side {
        x < free.minX + free.width / 3 ? .left : x > free.maxX - free.width / 3 ? .right : .bottom
    }
    /// A corner is pulled. The caption keeps its place and grows from there: at the bottom to both sides, at the edge of the screen inwards.
    func pulled(_ size: CGSize, by way: CGSize, _ corner: Corner) -> CGSize {
        // Away from the middle is larger, at every corner.
        let wider = way.width * (corner.isRight ? 1 : -1) * (self == .bottom ? 2 : 1)
        let taller = way.height * (corner.isTop ? 1 : -1) * (self == .bottom ? 1 : 2)
        return allowed(CGSize(width: size.width + wider, height: size.height + taller))
    }
    func allowed(_ size: CGSize) -> CGSize {
        CGSize(width: min(max(size.width, least.width), Self.most.width), height: min(max(size.height, least.height), Self.most.height))
    }
}

enum Corner: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight
    var isTop: Bool { self == .topLeft || self == .topRight }
    var isRight: Bool { self == .topRight || self == .bottomRight }
    var place: Alignment { isTop ? isRight ? .topTrailing : .topLeading : isRight ? .bottomTrailing : .bottomLeading }
    var turn: Angle { .degrees(isTop ? isRight ? 90 : 0 : isRight ? 180 : 270) }
    var pointer: FrameResizePosition { isTop ? isRight ? .topTrailing : .topLeading : isRight ? .bottomTrailing : .bottomLeading }
}

/// One line at the bottom of the screen, or with the conversation above it when there is room. It is moved by hand to one of three places,
/// its corners change its size, and the two letters the size of the text.
struct Caption: View {
    let talk: Talk, settings: Settings
    /// He holds it, or one of its corners. Nil: he lets go.
    var onMove: (Bool) -> Void = { _ in }, onPull: (Corner, Bool) -> Void = { _, _ in }
    @State private var isNear = false
    @State private var isHeld = false

    private var letters: CGFloat { settings.letters }
    private var isShort: Bool { settings.captionSize.height < 62 + 76 * letters }

    var body: some View {
        VStack(alignment: .leading, spacing: 9 * letters) {
            if !isShort {
                Conversation(talk: talk).frame(minHeight: settings.captionSize.height * 0.25)
                Rectangle().fill(Ink.button).frame(height: 1)
            }
            LiveLine(talk: talk, isShort: isShort).layoutPriority(1).allowsHitTesting(false).frame(maxHeight: isShort ? .infinity : nil)
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 11)
        .background(Ink.paper.gesture(drag { onMove($0) }))
        .overlay(alignment: .top) { Capsule().fill(Ink.track).frame(width: 32, height: 4).padding(.top, 7).allowsHitTesting(false) }
        .overlay { if isNear || isHeld { tools } }
        .background(Hover { isNear = $0 })
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.panelScale, letters)
        .environment(\.colorScheme, settings.theme.isLight ? .light : .dark)
    }

    private var tools: some View {
        ZStack {
            HStack {
                letter(11, tr("Smaller text"), -0.1)
                Spacer()
                letter(15, tr("Larger text"), 0.1)
            }
            .padding(.horizontal, 24).padding(.top, isShort ? 0 : 7).frame(maxHeight: .infinity, alignment: isShort ? .center : .top)
            ForEach(Corner.allCases, id: \.self) { corner in
                UnevenRoundedRectangle(topLeadingRadius: 6).trim(from: 0, to: 1).stroke(.clear)
                    .overlay(alignment: .topLeading) { Hook().stroke(Ink.quiet, lineWidth: 2).frame(width: 9, height: 9).padding(6) }
                    .frame(width: 24, height: 24).contentShape(Rectangle()).rotationEffect(corner.turn)
                    .pointerStyle(.frameResize(position: corner.pointer)).gesture(drag { onPull(corner, $0) })
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.place).accessibilityHidden(true)
            }
        }
    }
    private func letter(_ size: CGFloat, _ name: String, _ step: Double) -> some View {
        Text("A").font(.system(size: size, weight: .semibold)).foregroundStyle(Ink.now).frame(width: 26, height: 24)
            .background(RoundedRectangle(cornerRadius: 7).fill(Ink.button)).onTap { settings.enlarge(step) }.accessibilityLabel(name).help(name)
    }
    /// The window moves under his hand, so where the mouse is on the screen counts and not where it is in here.
    private func drag(_ held: @escaping (Bool) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { _ in
            isHeld = true  // the mouse may run ahead of the window, and its corners have to stay
            held(true)
        }.onEnded { _ in
            isHeld = false
            held(false)
        }
    }
}

/// A rounded corner.
private struct Hook: Shape {
    func path(in rect: CGRect) -> Path {
        Path {
            $0.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            $0.addArc(tangent1End: rect.origin, tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: 5)
            $0.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

/// The three places, while he moves it.
struct Places: View {
    let frames: [CGRect], near: Int
    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(frames.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(i == near ? Color(0x6EE7B7).opacity(0.22) : .black.opacity(0.18))
                    .strokeBorder(i == near ? Color(0x6EE7B7) : .white.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    .frame(width: frames[i].width, height: frames[i].height).offset(x: frames[i].minX, y: frames[i].minY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
