import AudioLevels
import SwiftUI

/// The meter's own easing between frames: where the bars and caps were, where
/// they are going, and since when.
///
/// The meter used to hand this to SwiftUI with `.animation(_:value:)`. That
/// ran at the display's full refresh rate, 120 times a second on a ProMotion
/// iPhone, for a meter fed ten frames a second, and each pass was a SwiftUI
/// update on the main thread (DECISIONS.md, 2026-12-06). Easing here lets
/// ``AudioLevelsView`` pick its own frame rate.
///
/// `nonisolated` because it is arithmetic on values, and this target defaults
/// to main-actor isolation.
nonisolated struct LevelMotion: Equatable, Sendable {
    struct Frame: Equatable, Sendable {
        var bars: [CGFloat] = []
        var caps: [CGFloat] = []
    }

    private var from = Frame()
    private(set) var target = Frame()
    private var start = Date.distantPast
    private var easing: AudioLevelsView.Easing?

    /// Counts retargets, so a view can tell one move from the next.
    private(set) var generation = 0

    /// How long after `start` the meter stops moving.
    var duration: TimeInterval {
        easing?.duration ?? 0
    }

    /// Heads for `target` from wherever the meter is at `now`, so a new frame
    /// that lands mid-move bends the motion instead of restarting it. A `nil`
    /// easing jumps.
    mutating func retarget(to target: Frame, at now: Date, easing: AudioLevelsView.Easing?) {
        from = frame(at: now)
        self.target = target
        self.easing = easing
        start = now
        generation &+= 1
    }

    /// What to draw at `date`.
    func frame(at date: Date) -> Frame {
        guard let easing, easing.duration > 0 else { return target }
        let elapsed = date.timeIntervalSince(start)
        guard elapsed < easing.duration else { return target }
        let progress = CGFloat(UnitCurve.easeOut.value(at: max(0, elapsed) / easing.duration))
        return Frame(
            bars: Self.mix(from.bars, target.bars, progress),
            caps: Self.mix(from.caps, target.caps, progress),
        )
    }

    /// Band by band. A band the starting frame doesn't have starts at zero.
    private static func mix(_ from: [CGFloat], _ target: [CGFloat], _ progress: CGFloat) -> [CGFloat] {
        target.indices.map { band in
            let origin = band < from.count ? from[band] : 0
            return origin + (target[band] - origin) * progress
        }
    }
}

/// Turns level frames into what a meter draws: the display curve applied, and
/// peak caps tracked. Shared by ``AudioLevelsView`` and the layer-backed meter
/// so both draw the same thing.
nonisolated struct LevelFrameBuilder: Sendable {
    var showsPeaks: Bool
    var displayExponent: Float
    private var peakHold = PeakHold()

    init(showsPeaks: Bool, displayExponent: Float = AudioLevelsView.defaultDisplayExponent) {
        self.showsPeaks = showsPeaks
        self.displayExponent = displayExponent
    }

    mutating func frame(for levels: AudioLevels) -> LevelMotion.Frame {
        guard showsPeaks else {
            return LevelMotion.Frame(bars: levels.bands.map(displayed), caps: [])
        }
        // A silent frame means "at rest" — stopped, paused, reconnecting — so
        // the caps drop with the bars rather than hanging where the music was.
        if levels.bands.allSatisfy({ $0 == 0 }) {
            peakHold = PeakHold(bandCount: levels.bands.count)
        } else {
            peakHold.update(with: levels)
        }
        let peaks = peakHold.peaks
        return LevelMotion.Frame(
            bars: levels.bands.map(displayed),
            caps: levels.bands.indices.map { displayed($0 < peaks.count ? peaks[$0] : 0) },
        )
    }

    private func displayed(_ level: Float) -> CGFloat {
        CGFloat(pow(min(1, max(0, level)), displayExponent))
    }
}
