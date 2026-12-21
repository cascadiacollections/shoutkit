/// Toast copy and trigger for importing favorites.
///
/// The toast is feedback for an import that added at least one favorite.
/// An import that added nothing, a cancelled picker, or a failed read stays
/// silent. iCloud sync never reaches this check: the view only asks after
/// the listener finishes an import they started. Reduce Motion does not
/// hide the toast; it only skips the slide.
public enum ImportToast: Sendable {
    public static func shouldShow(addedCount: Int) -> Bool {
        addedCount > 0
    }

    public static func message(addedCount: Int) -> String {
        if addedCount == 1 {
            return "Imported 1 favorite"
        }
        return "Imported \(addedCount) favorites"
    }
}
