import Foundation
import Persistence
import Playback
import PlaybackEngineAudioStreaming
import RadioDirectory
import SwiftData

@MainActor
struct TVAppServices {
    let container: ModelContainer
    let libraryStore: LibraryStore
    let playbackController: PlaybackController
    let settingsStore: SettingsStore
    /// Exposed (the watch app does not) because the TV browses: `TVRootView` loads
    /// `topStations(limit:)` for its shelf, and there is no `Features/*` view model
    /// on this platform to hold a directory of its own.
    let directory: any RadioDirectoryProviding
}

/// Service graph for the tvOS app, modelled on `WatchAppDependencies`.
///
/// Like the watch, this calls `PlaybackController`'s **designated** initializer with
/// every collaborator explicit and **bypasses Factory entirely** — and so does *not*
/// call `registerProductionPlaybackEngine()`. That is deliberate: the Factory-resolved
/// path exists for the iOS app, and inheriting it here would resolve
/// `StubRadioPlaybackEngine` and play silence (see DECISIONS.md on the `os(iOS)` gates).
///
/// The engine is `AudioStreamingPlaybackEngine`, the same one the phone uses, injected
/// directly rather than resolved. Sharing the *engine* while keeping the *wiring*
/// explicit is the point: the TV gets ICY track metadata and the equalizer seam without
/// also inheriting an initializer that silently resolves a stub.
///
/// The WatchConnectivity last-station sync has no tvOS counterpart and is dropped: a TV
/// is not a companion device, so recents come from this device's own store.
@MainActor
enum TVAppDependencies {
    private static var services: TVAppServices?
    /// Has to match `HolmdelTVApp.entitlements` and the phone and watch apps;
    /// `.github/scripts/check-icloud-container.sh` holds them together.
    static let cloudKitContainerIdentifier = "iCloud.com.cascadiacollections.holmdel"

    @discardableResult
    static func bootstrap() -> TVAppServices {
        if let services {
            return services
        }

        // The tables a station's caption is checked against are built on
        // first use. Started here, off the main thread, so the first row
        // drawn does not wait for them.
        Task.detached(priority: .userInitiated) {
            StationGenre.warmUp()
        }

        let settingsStore = SettingsStore()
        // An unsigned build has no iCloud entitlement, and CloudKit crashes a
        // process that asks for a container without one.
        let syncs = settingsStore.isICloudSyncEnabled && CloudSyncEntitlement.isPresent()
        let container = ShoutKitModelContainer.makeContainer(
            cloudKitContainerIdentifier: syncs ? cloudKitContainerIdentifier : nil,
        )
        let libraryStore = LibraryStore(context: container.mainContext)
        libraryStore.observeRemoteChanges()
        let directory = CachingRadioDirectory(
            base: PreferredRadioDirectory(
                base: RadioBrowserDirectoryClient(userAgent: "Holmdel/0.1"),
                preferredStations: PreferredStations.all,
            ),
        )
        let playbackController = PlaybackController(
            directory: directory,
            output: AudioStreamingPlaybackEngine(),
            nowPlayingCenter: TVNowPlayingCenter(),
            playlistResolver: .live,
        )
        playbackController.onStationPlayed = { station in
            libraryStore.logRecent(station)
        }

        let services = TVAppServices(
            container: container,
            libraryStore: libraryStore,
            playbackController: playbackController,
            settingsStore: settingsStore,
            directory: directory,
        )
        Self.services = services
        return services
    }
}
