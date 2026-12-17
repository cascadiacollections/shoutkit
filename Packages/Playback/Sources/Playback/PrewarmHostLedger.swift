import Foundation
import Synchronization

/// Which hosts were warmed, and when: the per-host cooldown for
/// ``StationConnectionPrewarmer`` and the "was this host warm" answer for
/// time-to-first-audio.
///
/// A lock rather than actor state because the controller asks from the main
/// actor, synchronously, the moment a stream URL is resolved. Times are offsets
/// on an injected clock, so tests drive the cooldown with a `TestClock`.
public final class PrewarmHostLedger: Sendable {
    private struct Entry {
        var attemptedAt: Duration
        var readyAt: Duration?
    }

    private let window: Duration
    private let elapsed: @Sendable () -> Duration
    private let entries = Mutex<[PrewarmTarget: Entry]>([:])

    /// - Parameter window: how long after an attempt a host is skipped, and
    ///   how long after a successful handshake it counts as warm.
    public init(window: Duration = .seconds(60), clock: any Clock<Duration> = ContinuousClock()) {
        self.window = window
        elapsed = stopwatch(on: clock)
    }

    /// Takes the targets not attempted within the window and marks them
    /// attempted now, atomically, so two overlapping calls never both warm one
    /// host. Order is kept.
    func claim(_ targets: [PrewarmTarget]) -> [PrewarmTarget] {
        let now = elapsed()
        return entries.withLock { entries in
            targets.filter { target in
                if let entry = entries[target], now - entry.attemptedAt < window {
                    return false
                }
                entries[target] = Entry(attemptedAt: now, readyAt: nil)
                return true
            }
        }
    }

    /// Records that the handshake to `target` completed.
    func markReady(_ target: PrewarmTarget) {
        let now = elapsed()
        entries.withLock { entries in
            entries[target, default: Entry(attemptedAt: now)].readyAt = now
        }
    }

    /// Whether a warm-up reached this URL's host, port and scheme within the window.
    public func isWarm(_ url: URL) -> Bool {
        guard let target = PrewarmTarget(url: url) else { return false }
        let now = elapsed()
        return entries.withLock { entries in
            guard let readyAt = entries[target]?.readyAt else { return false }
            return now - readyAt < window
        }
    }
}
