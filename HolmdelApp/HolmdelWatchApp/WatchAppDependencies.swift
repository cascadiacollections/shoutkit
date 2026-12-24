import Foundation
import Persistence
import Playback
import RadioDirectory
import SwiftData
#if canImport(WatchConnectivity)
    import WatchConnectivity
#endif

@MainActor
struct WatchAppServices {
    let container: ModelContainer
    let libraryStore: LibraryStore
    let playbackController: PlaybackController
    let settingsStore: SettingsStore
}

@MainActor
enum WatchAppDependencies {
    private static var services: WatchAppServices?
    private static let watchLastStationSync = WatchLastStationSync()
    /// Has to match `HolmdelWatchApp.entitlements` and the phone and TV apps;
    /// `.github/scripts/check-icloud-container.sh` holds them together.
    static let cloudKitContainerIdentifier = "iCloud.com.cascadiacollections.holmdel"

    @discardableResult
    static func bootstrap() -> WatchAppServices {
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
            output: WatchRadioPlaybackEngine(),
            nowPlayingCenter: WatchNoopNowPlayingCenter(),
            playlistResolver: .live,
        )
        watchLastStationSync.activate()
        playbackController.onStationPlayed = { station in
            libraryStore.logRecent(station)
        }

        let services = WatchAppServices(
            container: container,
            libraryStore: libraryStore,
            playbackController: playbackController,
            settingsStore: settingsStore,
        )
        Self.services = services
        return services
    }

    static func playLastStation() {
        let services = bootstrap()
        let localRecent = services.libraryStore.mostRecentStation()
        guard let station = localRecent ?? watchLastStationSync.syncedStation() else { return }
        // No explicit logRecent here: `play` below reports the station through
        // `onStationPlayed`, which logs it. Logging it here as well counted a
        // phone-synced station's first watch play twice.

        switch services.playbackController.phase(for: station) {
        case .playing, .loading:
            break
        case .paused, .failed:
            services.playbackController.resume()
        case .idle:
            services.playbackController.play(station, trigger: .watch)
        }
    }
}

#if canImport(WatchConnectivity)

    private final class WatchLastStationSync: NSObject, WCSessionDelegate {
        private enum Keys {
            static let lastStation = "watchSync.lastStation"
        }

        private let session: WCSession?
        private let decoder = JSONDecoder()
        private let defaults: UserDefaults

        override init() {
            defaults = .standard
            if WCSession.isSupported() {
                let session = WCSession.default
                self.session = session
            } else {
                session = nil
            }
            super.init()
        }

        func activate() {
            session?.delegate = self
            session?.activate()
        }

        func syncedStation() -> Station? {
            guard let data = defaults.data(forKey: Keys.lastStation) else { return nil }
            // Best effort: an old/corrupt payload should simply clear the watch-side
            // fallback and let normal station discovery continue.
            return try? decoder.decode(Station.self, from: data)
        }

        func session(
            _: WCSession,
            activationDidCompleteWith _: WCSessionActivationState,
            error _: Error?,
        ) {}

        func session(_: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
            guard let data = applicationContext[Keys.lastStation] as? Data else { return }
            defaults.set(data, forKey: Keys.lastStation)
        }
    }

#else

    private final class WatchLastStationSync {
        func activate() {}
        func syncedStation() -> Station? {
            nil
        }
    }

#endif
