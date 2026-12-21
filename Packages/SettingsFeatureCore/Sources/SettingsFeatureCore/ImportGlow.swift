/// Whether Settings should play the glow after favorites are imported.
///
/// The glow is feedback for an import that added at least one favorite. An
/// import that added nothing, a cancelled picker, or a failed read stays
/// still. Reduce Motion skips the animation entirely. iCloud sync never
/// reaches this check: the view only asks after the listener finishes an
/// import they started.
public enum ImportGlow: Sendable {
    public static func shouldPlay(addedCount: Int, reduceMotion: Bool) -> Bool {
        addedCount > 0 && reduceMotion == false
    }
}
