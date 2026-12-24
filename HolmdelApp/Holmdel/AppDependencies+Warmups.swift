// The fire-and-forget work `bootstrap()` kicks off once the graph is built:
// Spotlight indexing and the genre tables. Nothing here is awaited, and nothing
// downstream depends on it finishing — which is exactly why it reads as its own
// file. Split out of AppDependencies.swift for the 400-line `file_length` limit
// CI enforces via `swiftlint --strict`.

import RadioDirectory

extension AppDependencies {
    /// Launch-time, fire-and-forget warmup: Spotlight indexing of known
    /// stations, so Siri can resolve "play ⟨station⟩" from a previous session.
    ///
    /// Also the tables a station's caption is checked against
    /// (`StationGenre`). They are built on first use, and without this the
    /// first use is the first tile Listen Now draws, on the main thread.
    static func scheduleLaunchWarmups() {
        Task {
            await StationEntityQuery().indexKnownStationsForSpotlight()
        }
        Task.detached(priority: .userInitiated) {
            StationGenre.warmUp()
        }
    }
}
