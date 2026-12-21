/// Whether Listen Now should burst the confirmation sparkle.
///
/// The sparkle watches the same tap counter as the Pow glow: it plays only
/// after the listener adds a favorite from that surface. Removing a favorite,
/// switching stations, and iCloud sync never reach this check. Reduce Motion
/// skips the particles entirely.
/// `nonisolated` because this package defaults to the main actor, and the
/// trigger is a pure value check the host tests call from a nonisolated suite.
public nonisolated enum ConfirmationSparkle: Sendable {
    public static func shouldPlay(confirmed: Bool, reduceMotion: Bool) -> Bool {
        confirmed && reduceMotion == false
    }
}
