import SwiftUI

/// The surface a small or wide logo sits on in ``HeroArtworkView``: one flat
/// colour, taken from the logo and a step lighter than the stage behind it.
///
/// It was a blurred copy of the logo over the card colour. At 280 pt that is
/// not a tint. NPR's three blocks came out as a grey patch round the logo with
/// an orange smear to its left and a blue one to its right, and the card
/// colour under it made the whole tile darker than the sheet it was on, so it
/// read as a hole. A grid tile is a third the size and keeps its wash.
///
/// **The hue is the logo's average colour**, not a generated one and not its
/// most common one. An average is what the blurred copy tends to as the blur
/// grows, so it cannot clash with the logo, for the reason a blur cannot
/// (DECISIONS.md, 2026-09-03). The most common colour of a logo with three
/// equal blocks is whichever block wins by a pixel.
///
/// **The brightness follows the wash behind the tile**, which
/// ``AmbientArtworkBackdrop`` makes from the same artwork: nine palette
/// colours spread across the screen. Beside the tile the wash is somewhere
/// between the brightest of the nine and their mean, so the plate starts
/// halfway between the two, is dimmed as the material and scrims over the wash
/// dim it, and is lifted by a quarter. The palette counts a transparent
/// background as black and the average does not, so taking the brightness
/// from the average put a pale slab on the dark stage a transparent logo gets.
enum HeroArtworkPlate {
    /// The band a palette sample's brightness is held in before it counts.
    /// The floor is the one the wash's colours have (`ArtworkLoader`), so the
    /// plate for a black logo is not under a stage that was lifted off black.
    /// The ceiling is the wash's on Now Playing.
    nonisolated static let brightnessBand = 0.22 ... 0.6

    /// `base + gain * channel` for each channel: what the material and the
    /// scrims do to the wash at the tile's height, times 1.25. An offset and a
    /// factor shared by the three channels keep the hue.
    nonisolated static let base = 0.08
    nonisolated static let gain = 0.53

    static func color(average: ArtworkRGB?, paletteBrightness: [Double]) -> Color {
        let plate = rgb(average: average, paletteBrightness: paletteBrightness)
        return Color(.sRGB, red: plate.red, green: plate.green, blue: plate.blue, opacity: 1)
    }

    nonisolated static func rgb(average: ArtworkRGB?, paletteBrightness: [Double]) -> ArtworkRGB {
        let tint = tint(average, brightness: washBrightness(paletteBrightness))
        return ArtworkRGB(
            red: base + gain * tint.red,
            green: base + gain * tint.green,
            blue: base + gain * tint.blue,
        )
    }

    /// Where the wash beside the tile is taken to be: halfway between the
    /// brightest palette sample and the mean of them, each held in the band.
    /// With no samples, the middle of the band.
    nonisolated static func washBrightness(_ paletteBrightness: [Double]) -> Double {
        let held = paletteBrightness.map { min(brightnessBand.upperBound, max(brightnessBand.lowerBound, $0)) }
        guard let brightest = held.max() else {
            return (brightnessBand.lowerBound + brightnessBand.upperBound) / 2
        }
        let mean = held.reduce(0, +) / Double(held.count)
        return (brightest + mean) / 2
    }

    /// The average colour with its brightest channel at `brightness` and its
    /// hue and saturation kept. No average, or a black one, has no hue to
    /// keep and gives a grey.
    nonisolated static func tint(_ average: ArtworkRGB?, brightness: Double) -> ArtworkRGB {
        guard let average, average.peak > 0 else {
            return ArtworkRGB(red: brightness, green: brightness, blue: brightness)
        }
        let factor = brightness / average.peak
        return ArtworkRGB(red: average.red * factor, green: average.green * factor, blue: average.blue * factor)
    }
}
