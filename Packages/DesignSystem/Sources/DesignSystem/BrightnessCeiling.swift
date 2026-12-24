import CoreGraphics
import SwiftUI
import UIKit

/// A colour as three sRGB components, for the arithmetic `Color` does not offer.
nonisolated struct ArtworkRGB: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    /// The brightest channel: what HSB calls brightness.
    var peak: Double {
        max(red, green, blue)
    }
}

/// Holds a colour's brightest channel under a ceiling without moving its hue.
///
/// A surface that draws white controls over a wash of artwork needs the wash
/// no brighter than some value, whatever the artwork is. Clamping each channel
/// by itself does that and changes the colour: a yellow of (0.97, 0.70, 0.13)
/// under 0.45 becomes (0.45, 0.45, 0.13), which is olive. One factor for all
/// three channels, `ceiling / peak`, gives (0.45, 0.32, 0.06): the same hue
/// and saturation, darker. A colour already under the ceiling is left alone.
enum BrightnessCeiling {
    /// The longer side of the bitmap a ceiling-held blur wash is drawn from.
    /// The wash is blurred by 60 pt across a whole screen, so it holds nothing
    /// a bitmap this size does not.
    nonisolated static let washMaxPixels = 96

    /// What the blur wash's `saturation(1.5)` does, applied here instead so
    /// the ceiling is the last thing done to a pixel.
    nonisolated static let washSaturation = 1.5

    nonisolated static func held(_ color: ArtworkRGB, under ceiling: Double) -> ArtworkRGB {
        let peak = color.peak
        guard peak > ceiling, peak > 0 else { return color }
        let factor = ceiling / peak
        return ArtworkRGB(red: color.red * factor, green: color.green * factor, blue: color.blue * factor)
    }

    /// A palette colour for the mesh wash, held under the ceiling.
    static func held(_ color: Color, under ceiling: Double) -> Color {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return color }
        let held = held(ArtworkRGB(red: red, green: green, blue: blue), under: ceiling)
        return Color(.sRGB, red: held.red, green: held.green, blue: held.blue, opacity: alpha)
    }

    /// The bitmap a blur wash draws when it has a ceiling: the artwork at
    /// ``washMaxPixels``, saturated as the wash always was, with every pixel
    /// held under the ceiling. A blur is a weighted average, so no blurred
    /// pixel is brighter than the brightest one that went in.
    ///
    /// `nil` if the bitmap cannot be drawn; the caller keeps the artwork.
    nonisolated static func wash(from image: UIImage, under ceiling: Double) async -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        return wash(from: cgImage, under: ceiling).map { UIImage(cgImage: $0) }
    }

    nonisolated static func wash(from cgImage: CGImage, under ceiling: Double) -> CGImage? {
        let longer = max(cgImage.width, cgImage.height)
        guard longer > 0 else { return nil }
        let scale = min(1, Double(washMaxPixels) / Double(longer))
        let width = max(1, Int((Double(cgImage.width) * scale).rounded()))
        let height = max(1, Int((Double(cgImage.height) * scale).rounded()))

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        // One closure for the draw, the pass over the pixels and `makeImage`:
        // the context writes through the pointer it was given, which is only
        // valid in here, and `makeImage` copies what is in it at that moment.
        return pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
                  )
            else { return nil }

            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            for offset in stride(from: 0, to: buffer.count, by: 4) {
                hold(pixelAt: offset, in: buffer, under: ceiling)
            }
            return context.makeImage()
        }
    }

    /// One premultiplied RGBA pixel: saturated, then held. Rounded down, so
    /// eight bits never put a channel back over the ceiling.
    private nonisolated static func hold(
        pixelAt offset: Int,
        in buffer: UnsafeMutableRawBufferPointer,
        under ceiling: Double,
    ) {
        let alpha = Double(buffer[offset + 3]) / 255
        guard alpha > 0 else { return }
        let straight = ArtworkRGB(
            red: min(1, Double(buffer[offset]) / 255 / alpha),
            green: min(1, Double(buffer[offset + 1]) / 255 / alpha),
            blue: min(1, Double(buffer[offset + 2]) / 255 / alpha),
        )
        let held = held(saturated(straight, by: washSaturation), under: ceiling)
        buffer[offset] = UInt8((held.red * alpha * 255).rounded(.down))
        buffer[offset + 1] = UInt8((held.green * alpha * 255).rounded(.down))
        buffer[offset + 2] = UInt8((held.blue * alpha * 255).rounded(.down))
    }

    /// Moves each channel away from the colour's luma by `amount`, as the
    /// `saturation` modifier does, and keeps the result a colour.
    nonisolated static func saturated(_ color: ArtworkRGB, by amount: Double) -> ArtworkRGB {
        let luma = 0.2126 * color.red + 0.7152 * color.green + 0.0722 * color.blue
        func channel(_ value: Double) -> Double {
            min(1, max(0, luma + (value - luma) * amount))
        }
        return ArtworkRGB(red: channel(color.red), green: channel(color.green), blue: channel(color.blue))
    }
}
