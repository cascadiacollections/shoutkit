import SwiftUI

/// How long a tile waits for its artwork before it draws the generated
/// placeholder instead.
///
/// A tile with an address to load is the plain card while the load is in
/// flight, so a station with a logo does not flash a monogram first. That
/// only works for a load that ends. A host that never answers kept the tile
/// an empty square for as long as it was on screen: "Instrumental Jazz" was
/// a white box in a list of logos. Past this wait the station gets its
/// placeholder, and the artwork replaces it if it ever arrives.
///
/// Long enough that a cached or ordinary load never shows the placeholder,
/// and short enough that the empty square is not read as a broken row.
enum ArtworkPlaceholderGrace {
    static let duration: Duration = .milliseconds(600)
}

extension View {
    /// Calls `allow` once `request` has been waited on for
    /// ``ArtworkPlaceholderGrace/duration``. A new request starts the wait
    /// again; one that goes away cancels it.
    func placeholderGrace(for request: ArtworkLoadRequest, allow: @escaping () -> Void) -> some View {
        task(id: request) {
            try? await Task.sleep(for: ArtworkPlaceholderGrace.duration)
            guard Task.isCancelled == false else { return }
            allow()
        }
    }
}
