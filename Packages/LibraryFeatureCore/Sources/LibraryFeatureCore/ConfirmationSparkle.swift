/// Whether Favorites should burst the confirmation sparkle.
///
/// The sparkle watches the same tap counters as the Pow glow: it plays only
/// after the listener adds a favorite or saves a station by URL. Removals,
/// refused adds, cancelled sheets, and iCloud sync never reach this check.
/// Reduce Motion skips the particles entirely.
public enum ConfirmationSparkle: Sendable {
    public static func shouldPlay(confirmed: Bool, reduceMotion: Bool) -> Bool {
        confirmed && reduceMotion == false
    }
}
