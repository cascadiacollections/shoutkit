import SwiftUI
import UIKit

/// Fixed values for the Now Playing stage, which is dark in both appearances.
///
/// The stage draws white controls over a wash of the station's artwork, so
/// what it needs fixed is whatever keeps white readable on a colour nobody
/// chose.
enum NowPlayingStage {
    /// The route picker's tint while audio is going somewhere else. A light
    /// blue rather than the brand accent, which is tuned for text on the
    /// system backgrounds and falls under 3:1 on a mid-tone wash.
    static let activeRouteTint = UIColor(red: 0.62, green: 0.83, blue: 1, alpha: 1)

    /// The brightest any channel of the backdrop may be, as an sRGB value.
    ///
    /// 0.45 has a relative luminance of 0.17, which puts white text on it at
    /// 4.8:1, and at 5.4:1 or better under the gradient that is always over
    /// it — with the backdrop at its ceiling in every channel, the worst case
    /// a white album sleeve can produce.
    static let backdropCeiling: Double = 0.45

    /// The brightest any channel of the artwork wash may be, under the
    /// material that is drawn over it.
    ///
    /// The wash is brought under this a pixel at a time with one factor for
    /// all three channels, so a yellow logo gives an amber stage
    /// (`BrightnessCeiling` in DesignSystem). ``backdropCeiling`` clamps each
    /// channel by itself and gave an olive one: 41 degrees in the artwork,
    /// 57 on the sheet.
    ///
    /// 0.6 is what the material brings to just under ``backdropCeiling``.
    /// Measured at the top of the sheet in the iOS 27.3 simulator, a wash of
    /// 0.45 reaches the screen at 0.34 and one of 0.68 at 0.47, so 0.6 is
    /// about 0.42 and the darken layer has nothing left to do to the wash. If
    /// a later material is brighter, that layer still holds the contrast and
    /// the cost is a few degrees of hue.
    static let washCeiling: Double = 0.6
}
