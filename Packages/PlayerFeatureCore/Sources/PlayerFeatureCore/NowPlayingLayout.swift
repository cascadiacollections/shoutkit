import Foundation

/// Which arrangement the Now Playing screen uses for the space it has.
///
/// The screen used to go side by side whenever it was wider than tall. That
/// holds on an iPhone in landscape, but a resizable window (iPad windowing,
/// iPhone Mirroring) can be only slightly wider than tall, and there the
/// artwork took most of the width: the overflow menu, the sleep timer and the
/// level meter ran off the trailing edge and the play/pause capsule collapsed
/// (#149). Side by side is now chosen only when the controls column it leaves
/// is still usable; otherwise the vertical stack, which scrolls, takes over.
///
/// Side by side is also only for a container too short to hold the stack. An
/// open iPhone Duo presents the sheet at 653 × 627 pt: wider than tall, with
/// room for a 361 pt column, so it went side by side and drew a 220 pt
/// artwork and its controls as a strip across the middle of an otherwise
/// empty sheet. The stack fits that height whole, so it gets the stack.
public enum NowPlayingLayout: Equatable, Sendable {
    /// Artwork above the title, level meter and controls.
    case vertical
    /// Artwork beside a column holding the title, level meter and controls.
    case sideBySide

    /// The narrowest controls column side by side may leave. The transport row
    /// alone is two 44 pt circles and a play/pause capsule with 16 pt gaps,
    /// about 200 pt before the capsule stops reading as one; the rest keeps
    /// the station name from wrapping a word per line.
    public static let minimumControlsColumnWidth: CGFloat = 260

    /// The height from which a container wider than tall still gets the
    /// vertical stack. The stack needs about 370 pt under its artwork, which
    /// is two fifths of the height, so it fits whole from about 620 pt and
    /// scrolls by a few points just under that. Every iPhone in landscape is
    /// far below this (440 pt at most); the open iPhone Duo's sheet, at
    /// 627 pt, is above it.
    public static let minimumVerticalHeight: CGFloat = 600

    /// The widest the vertical stack's column of title, meter and transport
    /// grows, not counting the screen's outer padding. Wider than any iPhone
    /// in portrait (392 pt of column at 440 pt), so it only applies in a sheet
    /// wider than a phone: the open iPhone Duo's (653 pt) and an iPad's page
    /// sheet. In the Duo's the title otherwise began 177 pt to the left of
    /// the artwork above it and the play/pause capsule ran the width of the
    /// sheet. Capped, the title begins 95 pt outside the artwork there. On
    /// an iPhone it is 37 pt (402 pt wide) to 56 pt (440 pt wide), and less
    /// on a narrower one, so the cap brings the title in and does not match
    /// a phone.
    public static let maximumVerticalColumnWidth: CGFloat = 440

    /// The column's limit for the text size in use, or `nil` for none.
    ///
    /// Accessibility sizes have none. They stack in every container, an
    /// iPhone in landscape included, and there the column is the full width
    /// of the screen: at AX5 that is about twenty characters a line for a
    /// station name and a track line of three lines each. Holding it to
    /// 440 pt would cut them short to bring the title in towards the artwork.
    public static func verticalColumnWidthLimit(isAccessibilitySize: Bool) -> CGFloat? {
        isAccessibilitySize ? nil : maximumVerticalColumnWidth
    }

    /// The artwork's edge length when side by side: as tall as the space
    /// allows less room for the grabber and padding, within 120...220 pt.
    public static func sideBySideArtworkSize(height: CGFloat) -> CGFloat {
        min(220, max(120, height - 64))
    }

    /// Picks the arrangement for a container of `width` × `height`.
    ///
    /// - Parameters:
    ///   - isAccessibilitySize: accessibility Dynamic Type sizes always stack,
    ///     because the column cannot hold the larger text at any width.
    ///   - spacing: the screen's outer padding, also used as the gap between
    ///     artwork and column, so side by side spends three of them on the row.
    public static func choose(
        width: CGFloat,
        height: CGFloat,
        isAccessibilitySize: Bool,
        spacing: CGFloat,
    ) -> NowPlayingLayout {
        guard width > height, height < minimumVerticalHeight, !isAccessibilitySize else { return .vertical }
        let columnWidth = width - sideBySideArtworkSize(height: height) - spacing * 3
        return columnWidth >= minimumControlsColumnWidth ? .sideBySide : .vertical
    }
}
