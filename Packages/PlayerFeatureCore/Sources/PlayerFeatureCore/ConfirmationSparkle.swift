/// Whether Now Playing should burst the confirmation sparkle.
///
/// The sparkle watches the same tap counters as the Pow glow: it plays only
/// after the listener adds a favorite or starts a sleep timer. Removals,
/// cancelled timers, station switches, and iCloud sync never reach this
/// check. Reduce Motion skips the particles entirely.
public enum ConfirmationSparkle: Sendable {
    public static func shouldPlay(confirmed: Bool, reduceMotion: Bool) -> Bool {
        confirmed && reduceMotion == false
    }
}
