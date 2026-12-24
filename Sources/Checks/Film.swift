import SwiftUI

/// The panel growing out of the notch, frame by frame on a clear ground, for the film of the README.
/// Every file name ends with how long the frame stands, in milliseconds.
@MainActor final class Film {
    private let m: Model, notch: CGSize, draw: (String, AnyView, CGSize) -> Void
    private var size: CGSize, count = 0

    init(_ m: Model, notch: CGSize, draw: @escaping (String, AnyView, CGSize) -> Void) {
        (self.m, self.notch, self.draw, size) = (m, notch, draw, notch)
    }

    /// The panel as it is now stands for so long. When it has another size than before, it grows there first.
    func show(width: CGFloat, for milliseconds: Int) {
        let new = CGSize(width: width, height: NSHostingView(rootView: Island(m: m, notch: notch)).fittingSize.height), old = size
        if new != old {
            for step in 1..<8 {
                let way = 1 - pow(1 - CGFloat(step) / 8, 3)
                let now = CGSize(width: old.width + (new.width - old.width) * way, height: old.height + (new.height - old.height) * way)
                frame(now, sees: max(0, way * 2 - 1), for: 40)
            }
        }
        frame(new, sees: 1, for: milliseconds)
        size = new
    }
    private func frame(_ size: CGSize, sees: Double, for milliseconds: Int) {
        let radius = size.height > notch.height ? 22.0 : 12.0
        let panel = Island(m: m, notch: notch).opacity(sees).frame(width: size.width, height: size.height, alignment: .top).background(.black)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous))
            .frame(width: Island.width(m.settings.scale, notch), height: 400, alignment: .top)
        draw(String(format: "film-%02d-%d", count, milliseconds), AnyView(panel), CGSize(width: Island.width(m.settings.scale, notch), height: 400))
        count += 1
    }
}
