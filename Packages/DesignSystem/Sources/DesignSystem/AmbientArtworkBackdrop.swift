import SwiftUI

/// Full-bleed "acrylic" backdrop for hero surfaces, under a legibility
/// material so Liquid Glass controls and text read correctly on top.
///
/// Directory artwork is usually a small favicon, so the wash adapts to what
/// the bitmap can actually support: genuinely large artwork (≥512px) renders
/// as a classic blurred image wash, while small artwork becomes a 3×3
/// `MeshGradient` of its dominant colors — resolution-independent, so a tiny
/// icon still yields a rich multi-tone backdrop instead of a smeared solid.
///
/// Falls back to the brand spotlight gradient while artwork is loading or
/// unavailable, and to a flat brand background when the user has
/// Reduce Transparency enabled.
///
/// A surface that draws fixed-colour controls over the wash can give it a
/// `brightnessCeiling`. No pixel of the wash is then brighter than that in any
/// channel, and a colour brought down to it keeps its hue
/// (``BrightnessCeiling``). The ceiling is on the wash, under the material:
/// what reaches the screen is the material's rendering of it.
public struct AmbientArtworkBackdrop: View {
    /// Artwork at or above this pixel size has enough detail for a direct
    /// blur wash; anything smaller uses the color mesh.
    private static let blurWashMinPixels: CGFloat = 512

    private let artworkURL: URL?
    private let fallbackArtworkURL: URL?
    private let brightnessCeiling: Double?

    @State private var artwork: LoadedArtwork?
    /// The bitmap the blur wash draws when there is a ceiling. `nil` without
    /// one, for artwork that takes the mesh, and if it could not be made.
    @State private var heldWash: UIImage?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// - Parameter brightnessCeiling: The brightest any channel of the wash
    ///   may be, as an sRGB value from 0 to 1. `nil` leaves the wash as the
    ///   artwork gives it.
    public init(artworkURL: URL?, fallbackArtworkURL: URL? = nil, brightnessCeiling: Double? = nil) {
        self.artworkURL = artworkURL
        self.fallbackArtworkURL = fallbackArtworkURL
        self.brightnessCeiling = brightnessCeiling
    }

    public var body: some View {
        ZStack {
            if reduceTransparency {
                Color.shoutKitBackground
            } else {
                brandFallback
                ambientWash
                Rectangle()
                    .fill(.ultraThinMaterial)
                legibilityScrim
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onChange(of: artworkRequest) { _, _ in
            artwork = nil
            heldWash = nil
        }
        .task(id: artworkRequest) {
            let loaded = await ArtworkLoadPolicy.load(artworkRequest) { url in
                await ArtworkLoader.load(url)
            }
            let wash = await ceilingWash(for: loaded)
            // The store's await isn't cancellation-responsive, so a task
            // cancelled by a URL change still resumes here — without this
            // guard it would overwrite the new URL's artwork with the old.
            guard Task.isCancelled == false else { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                artwork = loaded
                heldWash = wash
            }
        }
    }

    /// Made before the artwork is shown, so the wash never appears unheld and
    /// then darkens.
    private func ceilingWash(for artwork: LoadedArtwork?) async -> UIImage? {
        guard let brightnessCeiling, let artwork, artwork.minPixelDimension >= Self.blurWashMinPixels else {
            return nil
        }
        return await BrightnessCeiling.wash(from: artwork.image, under: brightnessCeiling)
    }

    private var brandFallback: some View {
        LinearGradient.shoutKitSpotlight
            .opacity(0.35)
    }

    @ViewBuilder
    private var ambientWash: some View {
        if let artwork {
            Group {
                if artwork.minPixelDimension >= Self.blurWashMinPixels {
                    if let heldWash {
                        // Saturated already, before the ceiling.
                        blurWash(heldWash)
                    } else {
                        blurWash(artwork.image)
                            .saturation(BrightnessCeiling.washSaturation)
                    }
                } else if artwork.paletteGrid.count == 9 {
                    paletteMesh(meshColors(artwork.paletteGrid))
                }
            }
            .transition(.opacity)
        }
    }

    private func blurWash(_ image: UIImage) -> some View {
        Color.clear
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    // Overscan so the blur has no vignetted edges.
                    .scaleEffect(1.4)
                    .blur(radius: 60, opaque: true)
            }
            .clipped()
    }

    private func meshColors(_ palette: [Color]) -> [Color] {
        guard let brightnessCeiling else { return palette }
        return palette.map { BrightnessCeiling.held($0, under: brightnessCeiling) }
    }

    private func paletteMesh(_ colors: [Color]) -> some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.5, 0.5], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: colors,
        )
    }

    private var legibilityScrim: some View {
        LinearGradient(
            colors: [.black.opacity(0.05), .black.opacity(0.30)],
            startPoint: .top,
            endPoint: .bottom,
        )
    }

    private var artworkRequest: ArtworkLoadRequest {
        ArtworkLoadRequest(primaryURL: artworkURL, fallbackURL: fallbackArtworkURL)
    }
}

#Preview {
    ZStack {
        AmbientArtworkBackdrop(artworkURL: nil)
        Text("Fallback gradient")
    }
}
