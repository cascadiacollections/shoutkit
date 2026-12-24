import RadioDirectory
import SwiftUI
import UIKit

/// Async-loading station artwork with a graceful glass placeholder and an optional
/// "now playing" overlay.
///
/// Artwork loads through ``ArtworkThumbnailLoader`` rather than `AsyncImage`,
/// so the decoded bitmap is sized to this view (`size` × display scale)
/// instead of the source's native resolution, and repeated appearances in
/// lazy lists reuse the shared image cache instead of re-decoding.
///
/// Two sizings. A **fixed** one for rows and the mini-player, where the point
/// size is known and is also the decode size. And a **flexible** one for poster
/// grids, where the tile width is whatever the grid hands the cell: the view
/// stays square and fills the width, and decoding is sized from an explicit
/// `decodeSize` hint instead. The hint is deliberately not the exact rendered
/// width — an adaptive grid's cell width is a fraction of the container and
/// isn't known until layout, and a decode size that varied per device would
/// fragment the thumbnail cache by a few points for no visible gain.
public struct StationArtworkView: View {
    /// The point size used by station list rows (`StationRow`). Exposed so
    /// artwork prefetching can request the exact same decoded size — and thus
    /// the same cache key — the row will ask for.
    public static let listSize: CGFloat = 52

    /// The decode size used by poster tiles in ``ShoutKitLayout/artworkColumns``,
    /// and the size a logo is measured against to decide whether it can fill.
    /// The widest cell that layout produces: just under 162 pt, at two columns
    /// in a narrow window (a phone's are 106 to 128). It was 220, which called
    /// a 400 px logo too small to fill a 345 px tile.
    public static let posterDecodeSize: CGFloat = 164

    /// The target decode size, in pixels, for list-row artwork at a given
    /// display scale — the value to pass to `ArtworkThumbnailLoader.prefetch`.
    public static func listPixelSize(displayScale: CGFloat) -> CGFloat {
        listSize * displayScale
    }

    /// The target decode size, in pixels, for poster-tile artwork.
    public static func posterPixelSize(displayScale: CGFloat) -> CGFloat {
        posterDecodeSize * displayScale
    }

    fileprivate enum Sizing {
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
            if case .flexible = self { true } else { false }
        }
    }

    /// How small a decoded bitmap may be, as a fraction of the pixels the tile
    /// wants, before it is inset over a generated backdrop instead of stretched
    /// to fill. Well below 1 on purpose: only genuinely tiny logos qualify, so a
    /// merely-imperfect image is still shown the normal way.
    private static let lowResolutionFraction: CGFloat = 0.7

    /// How far from square artwork may be before filling would crop away too
    /// much of it. Station logos are frequently wide wordmarks; cropping one to
    /// a square cuts the name in half, which is the one thing on the tile the
    /// artwork exists to say.
    private static let maximumFillAspectRatio: CGFloat = 1.35

    private let artworkURL: URL?
    private let fallbackArtworkURL: URL?
    private let sizing: Sizing
    private let cornerRadius: CGFloat
    private let isPlaying: Bool
    /// Tiles at least this wide mark the playing station with a small badge in
    /// a corner. Below it (rows, the mini-player) there is no corner to spare
    /// and the whole thumbnail dims instead. Well under the shelf's 96 pt,
    /// which shrinks with the text size.
    private static let playingBadgeMinimumSize: CGFloat = 72
    /// Identity for the generated placeholder — the station name. `nil` keeps
    /// the old generic glyph, which is right for surfaces with no name to show
    /// (track artwork, previews).
    private let placeholderSeed: String?
    /// True when a snapshot test supplied the bitmap. The load must not replace
    /// it. Production initializers leave this false.
    private let holdsProvidedThumbnail: Bool

    @State private var thumbnail: UIImage?
    /// The URL `thumbnail` was loaded for, so a reused row can drop the
    /// previous station's artwork instead of showing it under the new one.
    @State private var thumbnailURL: URL?
    /// The request the placeholder may stand in for (`emptyArtwork`).
    @State private var emptyRequest: ArtworkLoadRequest?
    @Environment(\.displayScale) private var displayScale

    public init(
        artworkURL: URL?,
        fallbackArtworkURL: URL? = nil,
        size: CGFloat = StationArtworkView.listSize,
        cornerRadius: CGFloat = ShoutKitRadius.small,
        isPlaying: Bool = false,
        placeholderSeed: String? = nil,
    ) {
        self.artworkURL = artworkURL
        self.fallbackArtworkURL = fallbackArtworkURL
        sizing = .fixed(size)
        self.cornerRadius = cornerRadius
        self.isPlaying = isPlaying
        self.placeholderSeed = placeholderSeed
        holdsProvidedThumbnail = false
    }

    /// Square artwork that fills the width it is given — the poster-grid tile.
    public static func filling(
        artworkURL: URL?,
        fallbackArtworkURL: URL? = nil,
        cornerRadius: CGFloat = ShoutKitRadius.poster,
        isPlaying: Bool = false,
        decodeSize: CGFloat = StationArtworkView.posterDecodeSize,
        placeholderSeed: String? = nil,
    ) -> StationArtworkView {
        StationArtworkView(
            artworkURL: artworkURL,
            fallbackArtworkURL: fallbackArtworkURL,
            sizing: .flexible(decode: decodeSize),
            cornerRadius: cornerRadius,
            isPlaying: isPlaying,
            placeholderSeed: placeholderSeed,
        )
    }

    private init(
        artworkURL: URL?,
        fallbackArtworkURL: URL?,
        sizing: Sizing,
        cornerRadius: CGFloat,
        isPlaying: Bool,
        placeholderSeed: String?,
        providedThumbnail: UIImage? = nil,
    ) {
        self.artworkURL = artworkURL
        self.fallbackArtworkURL = fallbackArtworkURL
        self.sizing = sizing
        self.cornerRadius = cornerRadius
        self.isPlaying = isPlaying
        self.placeholderSeed = placeholderSeed
        holdsProvidedThumbnail = providedThumbnail != nil
        if let providedThumbnail {
            _thumbnail = State(initialValue: providedThumbnail)
            _thumbnailURL = State(initialValue: artworkURL)
        }
    }

    /// A tile that already shows `image`, for snapshot tests.
    ///
    /// The view loads in ``body``'s `.task`. `assertSnapshot` draws before that
    /// task runs, so a wide wordmark would still be the placeholder and the
    /// inset-versus-crop decision would not be in the picture. Production
    /// callers use the public initializers, which load.
    static func showingForSnapshot(_ image: UIImage, size: CGFloat) -> StationArtworkView {
        StationArtworkView(
            artworkURL: URL(fileURLWithPath: "/snapshot-wordmark"),
            fallbackArtworkURL: nil,
            sizing: .fixed(size),
            cornerRadius: ShoutKitRadius.small,
            isPlaying: false,
            placeholderSeed: nil,
            providedThumbnail: image,
        )
    }

    public var body: some View {
        // `Color.clear` as the sizing base, with everything else in overlays.
        // A `scaledToFill` image is deliberately larger than the size proposed
        // to it, so making it the root let it drive layout and the tiles grew
        // past the grid's padding to the screen edges. A Color accepts the
        // proposal exactly, and an overlay is bounded by its base.
        Color.clear
            .overlay { artworkLayer }
            .overlay { playingLayer }
            .modifier(SquareSizing(sizing: sizing))
            .clipShape(shape)
            // `.primary`, not white: a white hairline is invisible around a
            // white logo on a white canvas, which is where a tile most needs
            // an edge.
            .overlay { shape.strokeBorder(.primary.opacity(0.14), lineWidth: 0.5) }
            // After the clip and the edge, so both stay on the square when a
            // container shorter than it is wide squeezes the tile.
            .frame(maxWidth: sizing.fillsWidth ? .infinity : nil)
            .onChange(of: artworkRequest) { _, _ in
                guard holdsProvidedThumbnail == false else { return }
                thumbnail = nil
                thumbnailURL = nil
            }
            .task(id: artworkRequest) {
                guard holdsProvidedThumbnail == false else { return }
                await loadArtwork()
            }
            .placeholderGrace(for: artworkRequest) { if thumbnail == nil { emptyRequest = artworkRequest } }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    @ViewBuilder
    private var artworkLayer: some View {
        if let image = resolvedThumbnail {
            if shouldInset(image) {
                lowResolutionArtwork(image)
            } else {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        } else {
            emptyArtwork
        }
    }

    private var resolvedThumbnail: UIImage? {
        guard let thumbnail, thumbnailURL == artworkURL || thumbnailURL == fallbackArtworkURL else {
            return nil
        }
        return thumbnail
    }

    /// A small logo shown at a size it can actually hold, over a wash of itself.
    ///
    /// Stretching a 128 px favicon across a 500 px tile is what made half the
    /// grid look out of focus — ImageIO never upscales on decode, so the blur
    /// was this view's doing. The backdrop is a blurred copy of the same image
    /// rather than a generated colour: it is guaranteed to harmonise, because it
    /// *is* the artwork. A generated hue here put magenta behind one KEXP logo
    /// and green behind the other, which looked arbitrary because it was.
    ///
    /// The neutral card fill underneath matters for the common case of a logo
    /// with a transparent background, where the blurred copy contributes almost
    /// nothing and the tile would otherwise be see-through.
    ///
    /// The wash is the image drawn well past the tile and blurred, at low
    /// opacity: an even tint of the logo's colours edge to edge. At a smaller
    /// scale and higher opacity it was a glow in the middle that faded to the
    /// card colour before it reached the corners, so the tile had no edge, and
    /// the logo's own drop shadow then drew a second card inside it.
    private func lowResolutionArtwork(_ image: UIImage) -> some View {
        ZStack {
            Color.shoutKitCardBackground

            ArtworkWash(image: image)
                .opacity(0.28)

            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(insetPadding)
        }
    }

    /// No artwork at all — the only place a generated identity belongs, since
    /// there is nothing for it to clash with. That means no address to load,
    /// a load that came back empty, or one that outlasted its grace. Until
    /// then the tile is the plain card, so no monogram flashes before a logo.
    @ViewBuilder
    private var emptyArtwork: some View {
        if let placeholderSeed, artworkRequest.candidateURLs.isEmpty || emptyRequest == artworkRequest {
            ArtworkPlaceholder(seed: placeholderSeed)
        } else if placeholderSeed != nil {
            Color.shoutKitCardBackground
        } else {
            shape
                .fill(.tint.opacity(0.16))
                .overlay {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: sizing.decodeSize * 0.34))
                        .foregroundStyle(.tint)
                }
        }
    }

    /// Whether filling would damage this image — either by upscaling it past
    /// what it holds, or by cropping a non-square logo down to a square.
    private func shouldInset(_ image: UIImage) -> Bool {
        isLowResolution(image) || isFarFromSquare(image)
    }

    /// `UIImage(cgImage:)` carries scale 1, so `size` is the decoded pixel count
    /// — directly comparable with the pixels this tile asked for.
    private func isLowResolution(_ image: UIImage) -> Bool {
        let wanted = sizing.decodeSize * displayScale
        guard wanted > 0 else { return false }
        return max(image.size.width, image.size.height) < wanted * Self.lowResolutionFraction
    }

    /// A wide wordmark in a square tile: `scaledToFill` keeps the middle and
    /// throws away both ends, so "WXYZ 90.3 The Night" renders as "0.3 The N".
    /// Seen on a device the moment the directory served a station whose logo
    /// was not a square icon.
    private func isFarFromSquare(_ image: UIImage) -> Bool {
        let shorter = min(image.size.width, image.size.height)
        guard shorter > 0 else { return false }
        return max(image.size.width, image.size.height) / shorter > Self.maximumFillAspectRatio
    }

    private var insetPadding: CGFloat {
        switch sizing {
        case let .fixed(size): size * 0.16
        case .flexible: ShoutKitSpacing.medium
        }
    }

    /// A poster keeps its artwork and gets a badge; a thumbnail dims.
    ///
    /// Dimming a whole poster for a 12 pt indicator greyed out the one station
    /// on the screen that is playing — the tile that should be easiest to find,
    /// not the dullest. A thumbnail has no corner big enough for a badge, so it
    /// keeps the scrim.
    @ViewBuilder
    private var playingLayer: some View {
        if isPlaying {
            if showsPlayingBadge {
                PlayingIndicator(color: .white, isAnimating: true)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.6), in: Circle())
                    .padding(ShoutKitSpacing.extraSmall)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else {
                ZStack {
                    shape.fill(.black.opacity(0.35))
                    PlayingIndicator(color: .white, isAnimating: true)
                }
            }
        }
    }

    private var showsPlayingBadge: Bool {
        switch sizing {
        case let .fixed(size): size >= Self.playingBadgeMinimumSize
        case .flexible: true
        }
    }

    private func loadArtwork() async {
        let loaded = await ArtworkLoadPolicy.loadWithSource(artworkRequest) { url in
            await ArtworkThumbnailLoader.thumbnail(
                for: url,
                maxPixelSize: sizing.decodeSize * displayScale,
            )
        }
        // A task cancelled by a URL change can still resume here with a stale
        // (or nil, from a cancelled fetch) result — don't let it clobber the
        // replacement task's image.
        guard Task.isCancelled == false else { return }
        thumbnail = loaded?.artwork
        thumbnailURL = loaded?.sourceURL
        emptyRequest = loaded == nil ? artworkRequest : nil
    }

    private var artworkRequest: ArtworkLoadRequest {
        ArtworkLoadRequest(primaryURL: artworkURL, fallbackURL: fallbackArtworkURL)
    }
}

/// Applies the square geometry for either sizing. Split out because the two
/// branches return different concrete types and can't be inlined into `body`
/// without erasing them.
private struct SquareSizing: ViewModifier {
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

#Preview {
    VStack {
        HStack {
            StationArtworkView(artworkURL: nil)
            StationArtworkView(artworkURL: nil, isPlaying: true)
        }
        LazyVGrid(columns: ShoutKitLayout.artworkColumns, spacing: ShoutKitLayout.posterSpacing) {
            StationArtworkView.filling(artworkURL: nil, placeholderSeed: "KEXP 90.3 FM")
            StationArtworkView.filling(artworkURL: nil, isPlaying: true, placeholderSeed: "Groove Salad")
        }
    }
    .padding()
    .tint(.shoutKitAccent)
}
