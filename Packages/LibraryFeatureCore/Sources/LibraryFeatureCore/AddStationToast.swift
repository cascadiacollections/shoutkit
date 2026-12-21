/// Toast copy and trigger for saving a station by URL.
///
/// The toast is feedback for a save whose result is a new row the listener
/// may not be looking at, because the add sheet has just dismissed. A refused
/// URL, a duplicate, or a cancelled sheet stays silent. Reduce Motion does
/// not hide the toast; it only skips the slide.
public enum AddStationToast: Sendable {
    public static func shouldShow(added: Bool) -> Bool {
        added
    }

    public static func message(stationName: String) -> String {
        "Saved \(stationName)"
    }
}
