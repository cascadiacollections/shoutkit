import SwiftUI
import UIKit

/// A blurred, overscanned copy of a logo: the tint behind a logo too small to
/// fill its tile.
///
/// Drawn in a `Canvas`, not as an `Image` with `scaleEffect`. A scaled view
/// keeps its scaled frame for accessibility whatever clips it, so VoiceOver
/// drew a 455 pt box round a 207 pt tile, over its neighbours, and hiding the
/// image from accessibility did not change that. A canvas is one view the size
/// of the tile, and what it draws outside its bounds is simply not drawn.
struct ArtworkWash: View {
    /// How far past the tile the image is drawn, so the logo's own colours,
    /// not its margins, are what reach the tile's edges.
    static let scale: CGFloat = 2.2

    let image: UIImage

    var body: some View {
        Canvas { context, size in
            context.addFilter(.blur(radius: 28))
            context.draw(Image(uiImage: image), in: Self.drawRect(imageSize: image.size, in: size))
        }
        .accessibilityHidden(true)
    }

    /// The image aspect-filled to ``scale`` times the tile's longer side and
    /// centred on it.
    nonisolated static func drawRect(imageSize: CGSize, in size: CGSize) -> CGRect {
        let side = max(size.width, size.height) * scale
        let aspect = imageSize.height > 0 && imageSize.width > 0 ? imageSize.width / imageSize.height : 1
        let drawn = aspect >= 1
            ? CGSize(width: side * aspect, height: side)
            : CGSize(width: side, height: side / aspect)
        return CGRect(
            x: (size.width - drawn.width) / 2,
            y: (size.height - drawn.height) / 2,
            width: drawn.width,
            height: drawn.height,
        )
    }
}
