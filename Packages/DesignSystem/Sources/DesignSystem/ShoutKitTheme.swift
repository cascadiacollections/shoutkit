import SwiftUI

public enum ShoutKitSpacing {
    public static let extraSmall: CGFloat = 6
    public static let small: CGFloat = 10
    public static let medium: CGFloat = 16
    public static let large: CGFloat = 24
    public static let extraLarge: CGFloat = 34
}

public enum ShoutKitRadius {
    public static let small: CGFloat = 10
    public static let medium: CGFloat = 16
    public static let large: CGFloat = 24
    public static let card: CGFloat = 20
    /// Poster tiles. Smaller than ``card`` because the tiles are: at three
    /// columns a tile is ~115 pt wide, and a 20 pt corner on that rounds away
    /// a sixth of each edge and the corners of every logo with it.
    public static let poster: CGFloat = 14
}

public enum ShoutKitLayout {
    /// Adaptive columns for station-row collections: one column at iPhone
    /// widths, two or more as the window widens (iPad, Split View, Stage
    /// Manager). The minimum is the narrowest supported pane — a 320 pt
    /// Split View / Slide Over window minus the screens' 16 pt horizontal
    /// padding — because an adaptive grid honors its minimum even when the
    /// container is narrower, overflowing instead of shrinking. The maximum
    /// keeps a row from stretching across a full iPad screen, which pushes
    /// the play affordance arm's-length from the label.
    public static let stationColumns = [
        GridItem(
            .adaptive(minimum: 288, maximum: 640),
            spacing: ShoutKitSpacing.small,
            alignment: .top,
        ),
    ]

    /// Adaptive columns for poster tiles — square artwork with a name and one
    /// line of metadata under it.
    ///
    /// Three columns on every iPhone (~115 pt tiles at 402 pt, ~106 pt on an
    /// iPhone SE), two in a 320 pt Split View pane, more as the window widens.
    /// It was two columns of ~170 pt, which showed six stations a screen and
    /// two above the fold; a station is recognised from its logo and name at
    /// two thirds of that size, and twelve fit. The minimum is below a third of
    /// the narrowest iPhone's content width on purpose: an adaptive grid honors
    /// its minimum even when the container is narrower and would otherwise
    /// overflow. The maximum stops a tile from ballooning into a poster on
    /// iPad, where the answer to more width is more stations on screen, not
    /// larger ones.
    public static let artworkColumns = [
        GridItem(
            .adaptive(minimum: 104, maximum: 180),
            spacing: posterSpacing,
            alignment: .top,
        ),
    ]

    /// The gap between poster tiles, and between a tile's rows of them.
    public static let posterSpacing: CGFloat = 12

    /// The width of a tile in a horizontal shelf. Deliberately a size smaller
    /// than the grid's ~115 pt: at nearly the same width the shelf's tiles
    /// almost, but not quite, lined up with the grid's columns, and the page
    /// read as one wall of tiles with a misaligned first row. At 96 pt three
    /// recents fit whole and the fourth is two-thirds showing, which is also
    /// the cue that the shelf scrolls.
    public static let shelfTileWidth: CGFloat = 96
}

public extension Color {
    /// Brand accent — used for tint, active playback, and prominent controls.
    ///
    /// Two appearances rather than one fixed value. The light-mode blue is dark
    /// enough to read as text on white, which makes it *too* dark to read as
    /// tinted text or a glyph on a near-black background — the same ink can't
    /// serve both, so dark mode gets a lifted variant at comparable contrast.
    static let shoutKitAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.36, green: 0.69, blue: 0.98, alpha: 1)
            : UIColor(red: 0.04, green: 0.44, blue: 0.72, alpha: 1)
    })

    /// A warmer secondary accent, used for the favorited heart. Lifted in dark
    /// appearance for the same reason as the accent above.
    static let shoutKitHighlight = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.00, green: 0.48, blue: 0.49, alpha: 1)
            : UIColor(red: 0.85, green: 0.24, blue: 0.25, alpha: 1)
    })

    /// The heart on a white disc, on artwork. Fixed, not ``shoutKitHighlight``:
    /// that one lifts to a pink in dark appearance, which is right on a dark
    /// row and wrong on a disc that is white in both.
    static let shoutKitSavedHeart = Color(red: 0.85, green: 0.24, blue: 0.25)

    /// The canvas discovery surfaces sit on.
    ///
    /// The system grouped background, not a hand-mixed near-white/near-black:
    /// it's the appearance `shoutKitCardBackground`, `List`'s inset-grouped
    /// style, and Liquid Glass are all tuned against, and it tracks the
    /// contexts a fixed color can't — sheets, popovers, and elevated
    /// presentations shift it, and Increase Contrast deepens it.
    static let shoutKitBackground = Color(.systemGroupedBackground)

    /// Fill for content cards sitting on ``shoutKitBackground``. Paired with it
    /// by the system, so the two keep a legible step apart in every appearance
    /// instead of collapsing to white-on-white or black-on-black.
    static let shoutKitCardBackground = Color(.secondarySystemGroupedBackground)
}

@MainActor
public extension LinearGradient {
    /// A soft brand gradient for spotlight/hero surfaces. Explicitly isolated:
    /// a static's default value evaluates in a nonisolated context even under
    /// default MainActor isolation, and it reads the isolated Color tokens.
    static let shoutKitSpotlight = LinearGradient(
        colors: [Color.shoutKitAccent, Color.shoutKitAccent.opacity(0.65), Color.shoutKitHighlight.opacity(0.75)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing,
    )
}

public extension Font {
    /// One step under the large navigation title, not two bold levels in a
    /// row: a section title labels a shelf, it does not compete with the screen.
    static let shoutKitSectionTitle = Font.title3.weight(.semibold)
    /// A poster tile's name, in the grid and on the shelf alike. `.headline`
    /// fit about eleven characters to a line of a ~115 pt tile; this fits
    /// about sixteen, and holds a name to two lines on the shelf's 96 pt
    /// tiles. The grid had `.subheadline` for a round: two name sizes on one
    /// screen, and names that had fitted one line wrapped to two.
    static let shoutKitCardTitle = Font.footnote.weight(.semibold)
}
