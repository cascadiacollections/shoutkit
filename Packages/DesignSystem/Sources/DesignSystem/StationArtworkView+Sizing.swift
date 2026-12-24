import SwiftUI

extension StationArtworkView {
    /// The two ways the artwork is sized: see the type's own documentation.
    enum Sizing {
        /// A known square edge, used for both layout and decoding.
        case fixed(CGFloat)
        /// Fills the cell's width and stays square; decodes at `decode` points.
        case flexible(decode: CGFloat)

        var decodeSize: CGFloat {
            switch self {
            case let .fixed(size): size
            case let .flexible(decode): decode
            }
        }

        var fillsWidth: Bool {
            if case .flexible = self {
                true
            } else {
                false
            }
        }
    }
}

/// Applies the square geometry for either sizing. Split out because the two
/// branches return different concrete types and can't be inlined into `body`
/// without erasing them.
struct SquareSizing: ViewModifier {
    let sizing: StationArtworkView.Sizing

    func body(content: Content) -> some View {
        switch sizing {
        case let .fixed(size):
            content.frame(width: size, height: size)
        case .flexible:
            content.aspectRatio(1, contentMode: .fit)
        }
    }
}
