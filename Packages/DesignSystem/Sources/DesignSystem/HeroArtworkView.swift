import SwiftUI

/// Now Playing hero artwork: one square tile that breathes with playback —
/// full size while playing, gently recessed while paused.
///
/// Directory artwork is usually a small favicon, so a bitmap is never stretched
/// past ~2.5× its native points. One that cannot fill the tile sits inset over
/// a blurred copy of itself, the same treatment a grid tile gives a small logo
/// (``StationArtworkView``). The tile keeps its full footprint either way, so
/// layout never jumps. A station with no artwork at all gets its generated
/// ``ArtworkPlaceholder`` when the caller passes its name.
///
/// There is no glass here. The tile used to sit on a clear glass plate with a
/// specular rim, which put the material on the one thing on the screen that is
/// content and made a small logo look like a control. Glass is for the
/// transport row underneath.
///
/// Honors Reduce Motion (drops the spring scale).
public struct HeroArtworkView: View {
    /// How far beyond its native point size a bitmap may be stretched before
    /// it reads as blurry rather than merely soft.
    private static let maxUpscale: CGFloat = 2.5

    /// Smallest inset logo that still reads from arm's length.
    private static let minInsetSize: CGFloat = 120

    /// How far from square artwork may be before filling would crop away too
    /// much of it — the same threshold as ``StationArtworkView``.
    private static let maximumFillAspectRatio: CGFloat = 1.35

    private let artworkURL: URL?
    private let fallbackArtworkURL: URL?
    private let size: CGFloat
    private let isPlaying: Bool
    private let placeholderSeed: String?

    @State private var artwork: LoadedArtwork?
    /// The request the placeholder may stand in for: one that finished with
    /// no image, or has been waited on past `ArtworkPlaceholderGrace`.
    @State private var emptyRequest: ArtworkLoadRequest?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter placeholderSeed: The station name, for the generated tile
    ///   shown when there is no artwork. `nil` keeps the generic glyph.
    public init(
        artworkURL: URL?,
        fallbackArtworkURL: URL? = nil,
        size: CGFloat = 280,
        isPlaying: Bool = false,
        placeholderSeed: String? = nil,
    ) {
        self.artworkURL = artworkURL
        self.fallbackArtworkURL = fallbackArtworkURL
        self.size = size
        self.isPlaying = isPlaying
        self.placeholderSeed = placeholderSeed
    }

    public var body: some View {
        // `Color.clear` as the sizing base with the artwork in an overlay, for
        // the reason `StationArtworkView` gives: a `scaledToFill` image is
        // larger than the size proposed to it and would otherwise drive layout.
        Color.clear
            .overlay { tile }
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
            .shadow(
                color: .black.opacity(isPlaying ? 0.35 : 0.20),
                radius: isPlaying ? 28 : 14,
                y: isPlaying ? 14 : 8,
            )
            .scaleEffect(playbackScale)
            .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.75), value: isPlaying)
            .onChange(of: artworkRequest) { _, _ in
                artwork = nil
            }
            .task(id: artworkRequest) {
                let loaded = await ArtworkLoadPolicy.load(artworkRequest) { url in
                    await ArtworkLoader.load(url)
                }
                // The store's await isn't cancellation-responsive, so a task
                // cancelled by a URL change still resumes here — without this
                // guard it would overwrite the new URL's artwork with the old.
                guard Task.isCancelled == false else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                    artwork = loaded
                    emptyRequest = loaded == nil ? artworkRequest : nil
                }
            }
            .placeholderGrace(for: artworkRequest) {
                if artwork == nil {
                    emptyRequest = artworkRequest
                }
            }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: size < 200 ? ShoutKitRadius.medium : ShoutKitRadius.large,
            style: .continuous,
        )
    }

    @ViewBuilder
    private var tile: some View {
        if let artwork {
            if shouldInset(artwork) {
                insetArtwork(artwork.image)
            } else {
                Image(uiImage: artwork.image)
                    .resizable()
                    .scaledToFill()
            }
        } else {
            placeholder
        }
    }

    /// A small or wide logo at a size it can hold, over a wash of itself. The
    /// neutral fill underneath is for logos with a transparent background,
    /// where the blurred copy contributes almost nothing.
    private func insetArtwork(_ image: UIImage) -> some View {
        ZStack {
            Color.shoutKitCardBackground

            // The tile's wash, for the tile's reason: a blurred `Image` scaled
            // past the frame keeps its full size as an accessibility frame
            // whatever clips it, and is a second "image" for VoiceOver.
            ArtworkWash(image: image)
                .opacity(0.4)

            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: insetSize, height: insetSize)
        }
    }

    /// The generated tile only once there is nothing to wait for: no address
    /// to load, a load that came back empty, or one that has run past
    /// `ArtworkPlaceholderGrace`. Between two album covers that arrive in
    /// time the tile is the plain card, not a monogram.
    @ViewBuilder
    private var placeholder: some View {
        if let placeholderSeed, artworkRequest.candidateURLs.isEmpty || emptyRequest == artworkRequest {
            ArtworkPlaceholder(seed: placeholderSeed)
        } else if placeholderSeed != nil {
            Color.shoutKitCardBackground
        } else {
            shape
                .fill(.tint.opacity(0.16))
                .overlay {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: size * 0.34))
                        .foregroundStyle(.tint)
                }
        }
    }

    /// Whether filling would damage this image: stretched past what it holds,
    /// or a wide wordmark cropped to its middle.
    private func shouldInset(_ artwork: LoadedArtwork) -> Bool {
        let nativePoints = artwork.minPixelDimension / displayScale
        if nativePoints * Self.maxUpscale < size {
            return true
        }
        guard artwork.minPixelDimension > 0 else { return false }
        let longer = max(artwork.pixelSize.width, artwork.pixelSize.height)
        return longer / artwork.minPixelDimension > Self.maximumFillAspectRatio
    }

    /// The box an inset logo is fitted into: as large as the bitmap allows,
    /// never smaller than a readable badge, and always inside a margin.
    ///
    /// Measured on the longer side, which is the one a fitted logo is limited
    /// by. On the shorter one a 600 x 100 wordmark was given a 120 pt box and
    /// drawn at 0.6 of its own size in the middle of a 280 pt tile.
    private var insetSize: CGFloat {
        guard let artwork else { return size }
        let nativePoints = max(artwork.pixelSize.width, artwork.pixelSize.height) / displayScale
        let margin = size * 0.14
        return min(size - margin * 2, max(Self.minInsetSize, nativePoints * Self.maxUpscale))
    }

    private var playbackScale: CGFloat {
        if reduceMotion {
            return 1
        }
        return isPlaying ? 1 : 0.85
    }

    private var artworkRequest: ArtworkLoadRequest {
        ArtworkLoadRequest(primaryURL: artworkURL, fallbackURL: fallbackArtworkURL)
    }
}

#Preview {
    ZStack {
        AmbientArtworkBackdrop(artworkURL: nil)
        VStack(spacing: 40) {
            HeroArtworkView(artworkURL: nil, size: 200, isPlaying: true, placeholderSeed: "KEXP 90.3 FM")
            HeroArtworkView(artworkURL: nil, size: 200, isPlaying: false)
        }
    }
    .tint(.shoutKitAccent)
}
