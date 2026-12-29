/// Peak caps for a level meter: each band's cap jumps to any louder level,
/// holds there for ``holdDuration``, then falls at ``fallRate`` until a level
/// catches it and starts a new hold. Decay is time-based rather than
/// frame-based, so the fall rate is independent of frame timing.
public struct PeakHold: Sendable, Equatable {
    public static let holdDuration = Duration.milliseconds(600)

    /// Full scale per second.
    public static let fallRate: Float = 0.9

    public private(set) var peaks: [Float]
    private var heldSince: [ContinuousClock.Instant?]
    private var lastUpdate: ContinuousClock.Instant?

    public init(bandCount: Int = AudioLevels.defaultBandCount) {
        let count = max(0, bandCount)
        peaks = Array(repeating: 0, count: count)
        heldSince = Array(repeating: nil, count: count)
    }

    /// Advances the caps to `now` against `levels`. A change in band count
    /// resets them.
    public mutating func update(with levels: AudioLevels, at now: ContinuousClock.Instant = .now) {
        if levels.bands.count != peaks.count {
            self = PeakHold(bandCount: levels.bands.count)
        }
        let effectiveNow = lastUpdate.map { max($0, now) } ?? now
        let previousUpdate = lastUpdate ?? effectiveNow
        lastUpdate = effectiveNow
        for (band, rawLevel) in levels.bands.enumerated() {
            let level = rawLevel.isFinite ? min(1, max(0, rawLevel)) : 0
            if level >= peaks[band] {
                peaks[band] = level
                heldSince[band] = effectiveNow
                continue
            }
            var decayStart = previousUpdate
            if let since = heldSince[band] {
                let expiry = since + Self.holdDuration
                guard effectiveNow >= expiry else { continue }
                // Only the portion of this interval after the hold can decay.
                decayStart = max(previousUpdate, expiry)
                heldSince[band] = nil
            }
            let elapsed = Self.seconds(effectiveNow - decayStart)
            let decayedPeak = peaks[band] - Self.fallRate * elapsed
            peaks[band] = max(level, decayedPeak)
            if level >= decayedPeak {
                heldSince[band] = effectiveNow
            }
        }
    }

    private static func seconds(_ duration: Duration) -> Float {
        let (seconds, attoseconds) = duration.components
        return Float(seconds) + Float(attoseconds) / 1e18
    }
}
