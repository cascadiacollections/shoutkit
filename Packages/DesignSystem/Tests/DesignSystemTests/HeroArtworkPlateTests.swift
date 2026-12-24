import CoreGraphics
@testable import DesignSystem
import Testing
import UIKit

/// The plate a small logo sits on in the Now Playing hero: the logo's average
/// colour, at a brightness taken from the wash's palette.
@MainActor
struct HeroArtworkPlateTests {
    private static let floorPeak = HeroArtworkPlate.base
        + HeroArtworkPlate.gain * HeroArtworkPlate.brightnessBand.lowerBound
    private static let ceilingPeak = HeroArtworkPlate.base
        + HeroArtworkPlate.gain * HeroArtworkPlate.brightnessBand.upperBound

    @Test
    func `the average of a logo on a transparent background is the logo's colour`() throws {
        // Red on the left half, nothing on the right.
        let image = try #require(makeImage { context in
            context.setFillColor(UIColor(red: 0.8, green: 0.2, blue: 0.1, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 48, height: 96))
        })
        let average = try #require(ArtworkLoader.averageColor(from: image))

        // Averaged with the empty half as black it would be (0.4, 0.1, 0.05).
        #expect(abs(average.red - 0.8) < 0.02)
        #expect(abs(average.green - 0.2) < 0.02)
        #expect(abs(average.blue - 0.1) < 0.02)
    }

    @Test
    func `artwork with nothing opaque in it has no average`() throws {
        let image = try #require(makeImage { _ in })
        #expect(ArtworkLoader.averageColor(from: image) == nil)
    }

    @Test
    func `the plate keeps the average's hue`() {
        let yellow = ArtworkRGB(red: 0xF7 / 255.0, green: 0xB2 / 255.0, blue: 0x22 / 255.0)
        let plate = HeroArtworkPlate.rgb(average: yellow, paletteBrightness: Array(repeating: 0.97, count: 9))

        #expect(abs(hue(of: plate) - hue(of: yellow)) < 0.01)
        // Every sample over the band: the plate is at its brightest.
        #expect(abs(plate.peak - Self.ceilingPeak) < 0.000_001)
    }

    @Test
    func `a logo with a transparent background gets a darker plate than the same logo filled`() {
        let orange = ArtworkRGB(red: 0.9, green: 0.45, blue: 0.1)
        // Filled: the palette is the logo's colour edge to edge. Transparent:
        // the palette reads the empty rows above and below as black.
        let filled = HeroArtworkPlate.rgb(average: orange, paletteBrightness: Array(repeating: 0.9, count: 9))
        let transparent = HeroArtworkPlate.rgb(
            average: orange,
            paletteBrightness: [0, 0, 0, 0.9, 0.9, 0.9, 0, 0, 0],
        )

        #expect(transparent.peak < filled.peak - 0.03)
        // Not down at the floor either: the wash beside the tile is lit by
        // the bright samples, and the plate has to stay over it.
        #expect(transparent.peak > Self.floorPeak + 0.03)
        #expect(abs(hue(of: transparent) - hue(of: filled)) < 0.01)
    }

    @Test
    func `the plate stays in its band whatever the artwork`() {
        let averages: [ArtworkRGB?] = [
            nil,
            ArtworkRGB(red: 0, green: 0, blue: 0),
            ArtworkRGB(red: 1, green: 1, blue: 1),
            ArtworkRGB(red: 0.02, green: 0.01, blue: 0.03),
            ArtworkRGB(red: 0, green: 0.4, blue: 1),
        ]
        let palettes: [[Double]] = [
            [],
            Array(repeating: 0, count: 9),
            Array(repeating: 1, count: 9),
            [0, 0, 0, 0, 1, 0, 0, 0, 0],
        ]
        for average in averages {
            for palette in palettes {
                let plate = HeroArtworkPlate.rgb(average: average, paletteBrightness: palette)
                #expect(plate.peak >= Self.floorPeak - 0.000_001)
                #expect(plate.peak <= Self.ceilingPeak + 0.000_001)
                #expect(min(plate.red, plate.green, plate.blue) >= HeroArtworkPlate.base - 0.000_001)
            }
        }
    }

    @Test
    func `black artwork, and artwork with no average, get a grey plate`() {
        let palette = Array(repeating: 0.0, count: 9)
        for average in [nil, ArtworkRGB(red: 0, green: 0, blue: 0)] {
            let plate = HeroArtworkPlate.rgb(average: average, paletteBrightness: palette)
            #expect(plate.red == plate.green && plate.green == plate.blue)
            #expect(abs(plate.peak - Self.floorPeak) < 0.000_001)
        }
    }

    // MARK: - Helpers

    private func hue(of color: ArtworkRGB) -> Double {
        var hue: CGFloat = 0
        UIColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
            .getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
        return Double(hue) * 360
    }

    /// A 96 px square, transparent until `draw` fills it.
    private func makeImage(draw: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: 96,
                  height: 96,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
              )
        else { return nil }
        draw(context)
        return context.makeImage()
    }
}
