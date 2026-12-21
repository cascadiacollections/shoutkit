/// Whether a station list should play the favorite-added glow.
///
/// The glow is feedback for the listener adding a favorite from that surface.
/// Removing a favorite is the opposite action, so it stays still. Reduce
/// Motion skips the animation entirely. Station switches and iCloud sync never
/// reach this check: the view only asks after a tap that toggles a favorite.
public enum FavoriteGlow: Sendable {
    public static func shouldPlay(becameFavorite: Bool, reduceMotion: Bool) -> Bool {
        becameFavorite && reduceMotion == false
    }
}
