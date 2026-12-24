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
}
