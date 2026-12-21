/// Whether Favorites should play the glow after a station is added by URL.
///
/// The glow is feedback for a successful add. A refused URL, a duplicate, or a
/// cancelled sheet never reaches this check: the view only asks after the
/// station is saved. Reduce Motion skips the animation entirely.
public enum AddStationGlow: Sendable {
    public static func shouldPlay(added: Bool, reduceMotion: Bool) -> Bool {
        added && reduceMotion == false
    }
}
