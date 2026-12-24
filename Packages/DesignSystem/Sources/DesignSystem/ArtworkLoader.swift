import RadioDirectory
import SwiftUI
import UIKit

/// Station artwork decoded off the main actor, carrying the two things
/// `AsyncImage` can't provide: the bitmap's real pixel size and a 3×3
/// dominant-color grid. Radio-directory favicons are frequently tiny
/// (median ~180px across Radio Browser's most-clicked stations), so consumers
/// need the pixel size to avoid blurry upscales and the color grid to build
/// resolution-independent ambient backdrops.
public struct LoadedArtwork: Sendable {
    public let image: UIImage
    /// The decoded bitmap's pixel size. Decoding is capped at the loader's
    /// 840 px ceiling, so for oversized sources this is the downsampled size —
    /// every consumer decision (upscale caps, blur-wash gates) resolves well
    /// below the ceiling, so the distinction never shows.
    public let pixelSize: CGSize
    /// Row-major 3×3 grid of box-filtered colors, top-left first — shaped to
    /// feed a `MeshGradient` directly. Empty if sampling failed.
    public let paletteGrid: [Color]

    /// The most vibrant palette sample, tuned for use as a control tint over
    /// glass. `nil` when the artwork is effectively monochrome — callers
    /// should fall back to the brand accent.
    public let accentColor: Color?

    /// The mean of the artwork's colours, weighted by opacity so a logo on a
    /// transparent background is not averaged with nothing. `nil` for a
    /// bitmap with no opaque pixels. What ``HeroArtworkPlate`` is tinted from.
    let averageColor: ArtworkRGB?

    /// The brightness of each ``paletteGrid`` sample as it was read, before
    /// the nudges that make it a wash colour. Unlike ``averageColor`` these
    /// count a transparent area as black, which is how the wash sees it.
    let paletteBrightness: [Double]

    /// The bitmap's shorter edge in pixels — the honest measure of how far
    /// the artwork can be scaled up before it goes soft.
    public var minPixelDimension: CGFloat {
        min(pixelSize.width, pixelSize.height)
    }
}

public enum ArtworkLoader {
    /// Decode ceiling in pixels. The largest surface this pipeline feeds is
    /// the 280 pt Now Playing hero — 840 px on a 3× display; the ambient
    /// backdrop consumes the same bitmap through a heavy blur, so it needs no
    /// more resolution either. Decoding through ImageIO with this cap keeps
    /// an oversized favicon from pinning a multi-megabyte bitmap.
    /// `nonisolated`: read from the nonisolated decode pipeline, and the
    /// package's main-actor default would otherwise isolate it.
    private nonisolated static let maxDecodePixelSize: CGFloat = 840

    /// Loads and decodes artwork through ``ArtworkImageSource``. With the
    /// app's pipeline registered, concurrent callers for the same URL share
    /// one download and one decode, and a later caller reuses the cached
    /// bitmap. The Now Playing surface asks for the same artwork from several
    /// views at once (backdrop, hero, tint) — the palette pass below is cheap
    /// next to that, and it runs off the main thread on the decoded bitmap.
    ///
    /// Runs over `.artwork` rather than `.shared`: this hero art loads
    /// alongside an active audio stream, and `.artwork`'s `.background`
    /// service type keeps it from competing with the stream for priority on
    /// a weak connection (see `URLSessionHTTPTransport.artworkConfiguration()`).
    public nonisolated static func load(
        _ url: URL?,
        transport: any HTTPTransporting = URLSessionHTTPTransport.artwork,
    ) async -> LoadedArtwork? {
        guard let url,
              let image = await ArtworkImageSource.image(
                  url,
                  maxPixelSize: maxDecodePixelSize,
                  isPrefetch: false,
                  transport: transport,
              ),
              let cgImage = image.cgImage
        else { return nil }

        let samples = hsbSamples(from: cgImage)
        return LoadedArtwork(
            image: image,
            pixelSize: CGSize(width: cgImage.width, height: cgImage.height),
            paletteGrid: samples.map(ambientColor),
            accentColor: accentColor(from: samples),
            averageColor: averageColor(from: cgImage),
            paletteBrightness: samples.map { Double($0.brightness) },
        )
    }

    struct HSBSample {
        let hue: CGFloat
        let saturation: CGFloat
        let brightness: CGFloat
    }

    /// The bitmap drawn into a `side` × `side` square of premultiplied sRGB
    /// RGBA bytes, top row first. `nil` if the context cannot be made.
    private nonisolated static func rgbaSquare(
        of cgImage: CGImage,
        side: Int,
        quality: CGInterpolationQuality,
    ) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        // The buffer is passed via `withUnsafeMutableBytes` (not `&pixels`):
        // an inout-to-pointer conversion is only valid for the duration of
        // the initializer call, but the context writes through the pointer
        // again later, in `draw`.
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress,
                      width: side,
                      height: side,
                      bitsPerComponent: 8,
                      bytesPerRow: side * 4,
                      space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
                  )
            else { return false }

            context.interpolationQuality = quality
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return rendered ? pixels : nil
    }

    /// Downsamples the bitmap to a 3×3 grid (CoreGraphics box-filters the
    /// areas) and returns the samples as HSB, top-left first.
    private nonisolated static func hsbSamples(from cgImage: CGImage) -> [HSBSample] {
        let side = 3
        guard let pixels = rgbaSquare(of: cgImage, side: side, quality: .medium) else { return [] }

        // A bitmap context's first scanline in memory is the drawn image's TOP
        // row, so reading rows in buffer order already yields top-left first.
        return (0 ..< side).flatMap { row in
            (0 ..< side).map { column in
                let offset = (row * side + column) * 4
                var hue: CGFloat = 0
                var saturation: CGFloat = 0
                var brightness: CGFloat = 0
                UIColor(
                    red: CGFloat(pixels[offset]) / 255,
                    green: CGFloat(pixels[offset + 1]) / 255,
                    blue: CGFloat(pixels[offset + 2]) / 255,
                    alpha: 1,
                ).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
                return HSBSample(hue: hue, saturation: saturation, brightness: brightness)
            }
        }
    }

    /// Nudges a sample toward legible ambient tones: mild saturation boost,
    /// brightness clamped away from pure white/black so a favicon's flat
    /// background can't wash out the mesh.
    private nonisolated static func ambientColor(_ sample: HSBSample) -> Color {
        Color(
            hue: sample.hue,
            saturation: min(1, sample.saturation * 1.25),
            brightness: min(0.88, max(0.22, sample.brightness)),
        )
    }

    /// Elects the most vibrant sample — high saturation near mid brightness —
    /// and re-tunes it for control duty: saturated enough to read as a tint,
    /// brightness held to a band that keeps white glyphs legible on it.
    private nonisolated static func accentColor(from samples: [HSBSample]) -> Color? {
        func vibrancy(_ sample: HSBSample) -> CGFloat {
            sample.saturation * (1 - abs(sample.brightness - 0.55))
        }

        guard let best = samples.max(by: { vibrancy($0) < vibrancy($1) }),
              best.saturation >= 0.15
        else { return nil }

        return Color(
            hue: best.hue,
            saturation: max(0.55, min(1, best.saturation * 1.3)),
            brightness: min(0.72, max(0.38, best.brightness)),
        )
    }

    nonisolated static func paletteHSBSamples(from cgImage: CGImage) -> [HSBSample] {
        hsbSamples(from: cgImage)
    }

    /// The mean colour of the bitmap's opaque area.
    ///
    /// Summed over premultiplied pixels and divided by the summed alpha, which
    /// is the mean weighted by opacity: a pixel that is not there has no say,
    /// and a half-transparent edge has half of one.
    nonisolated static func averageColor(from cgImage: CGImage) -> ArtworkRGB? {
        let side = 16
        guard let pixels = rgbaSquare(of: cgImage, side: side, quality: .high) else { return nil }
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var alpha = 0.0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            red += Double(pixels[offset])
            green += Double(pixels[offset + 1])
            blue += Double(pixels[offset + 2])
            alpha += Double(pixels[offset + 3])
        }
        // Less than one opaque pixel in the 256: nothing to take a colour from.
        guard alpha >= 255 else { return nil }
        return ArtworkRGB(red: min(1, red / alpha), green: min(1, green / alpha), blue: min(1, blue / alpha))
    }
}
