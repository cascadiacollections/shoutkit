import FeatureFlags
import NowPlayingActivityKit
import Persistence
import Playback
import RadioDirectory
import SwiftData

/// Everything the app constructs exactly once and shares between the SwiftUI
/// scene and App Intents (which run in the same process but outside the view
/// hierarchy, so they can't reach the SwiftUI environment).
@MainActor
struct AppServices {
    let container: ModelContainer
    /// False when SwiftData failed to open its on-disk store and the app is
    /// running on a fallback in-memory store.
    let isPersistentStoreAvailable: Bool
    let libraryStore: LibraryStore
    let playbackController: PlaybackController
    let stationConnectionPrewarmer: StationConnectionPrewarmer
    let sleepTimer: SleepTimer
    let settingsStore: SettingsStore
    /// Retained for app lifetime so MetricKit subscription state remains active.
    let diagnosticsService: any DiagnosticsServicing
    let directory: any RadioDirectoryProviding
    /// The persisted-snapshot facet of `directory`. Present even when Application
    /// Support can't be resolved — it just has no saved stations to hand back.
    let directoryDiscoveryCache: any DirectoryDiscoveryCaching
    /// Retained here: its observation tasks hold it weakly, so this reference is
    /// what keeps the Quick Play widget's now-playing snapshot and artwork
    /// following playback for the app's lifetime.
    let nowPlayingWidgetCoordinator: NowPlayingWidgetCoordinator
    /// Retained here so UIKit lifecycle and post-audio lease observers stay
    /// alive for the app's lifetime.
    let storeLifecycleObserver: StoreLifecycleObserver
    let stationLaunchRouter: StationLaunchRouter
    let welcomeGenreRouter: WelcomeGenreRouter
}

// This file is the shared graph and the one call that assembles it. Each step
// `bootstrap()` delegates to lives in its own extension: the networking install
// in AppDependencies+Networking.swift, the diagnostics and directory stacks in
// +Factories.swift, the controller callbacks in +Callbacks.swift, and the
// post-launch warmups in +Warmups.swift. Splitting along those seams keeps this
// file under the 400-line `file_length` limit CI enforces via
// `swiftlint --strict` — the same remedy as the
// AudioStreamingPlaybackEngine+Session and PlaybackController+Internals splits.
@MainActor
enum AppDependencies {
    private(set) static var services: AppServices?

    /// Idempotent: the app root calls this at launch, and App Intents call it in
    /// `perform()` — whichever runs first constructs the shared graph, so an
    /// intent invoked during a cold launch never builds a second PlaybackController
    /// (two AVPlayers would fight over the audio session).
    @discardableResult
    static func bootstrap() -> AppServices {
        if let services {
            return services
        }

        installProcessWideServices()

        let settings = SettingsStore()
        let (container, store) = makeLibraryServices(settings: settings)
        let isPersistentStoreAvailable = ShoutKitModelContainer.isPersistentStoreAvailable
        let featureFlags = sharedFeatureFlags()
        let diagnosticsService = makeDiagnosticsService(settings: settings, featureFlags: featureFlags)
        let directoryServices = makeDirectory()
        let directory = registerProductionDirectory(directoryServices)
        let controller = PlaybackController(directory: directory)
        let stationConnectionPrewarmer = StationConnectionPrewarmer()
        configureTimeToFirstAudio(for: controller, prewarmer: stationConnectionPrewarmer)

        // A no-op on engines that don't support an equalizer (see
        // `RadioPlaybackEngine.supportsEqualizer`), and safe at `.normal`.
        controller.restoreEqualizerPreset(rawValue: settings.equalizerPresetRawValue)
        // Same no-op contract as above, for engines that don't support
        // `RadioPlaybackEngine.supportsSpatialAudio`.
        controller.restoreSpatialAudioPreference(isEnabled: settings.isSpatialAudioEnabled)

        configureCallbacks(
            for: controller,
            store: store,
            settings: settings,
            playReporter: directoryServices.playReporter,
        )

        let nowPlayingWidgetCoordinator = NowPlayingWidgetCoordinator()
        nowPlayingWidgetCoordinator.observe(controller)
        let sleepTimer = makeSleepTimer(for: controller)

        let services = AppServices(
            container: container,
            isPersistentStoreAvailable: isPersistentStoreAvailable,
            libraryStore: store,
            playbackController: controller,
            stationConnectionPrewarmer: stationConnectionPrewarmer,
            sleepTimer: sleepTimer,
            settingsStore: settings,
            diagnosticsService: diagnosticsService,
            directory: directory,
            directoryDiscoveryCache: directoryServices.discoveryCache,
            nowPlayingWidgetCoordinator: nowPlayingWidgetCoordinator,
            storeLifecycleObserver: StoreBackgroundAssertion.observeLifecycle(
                store: store,
                playbackController: controller,
            ),
            stationLaunchRouter: StationLaunchRouter(),
            welcomeGenreRouter: WelcomeGenreRouter(),
        )
        scheduleLaunchWarmups()
        // A background launch never gets a later scene-phase change to cover
        // a mirror event that started while the container was opening.
        store.noteScenePhaseForLock()

        Self.services = services
        return services
    }

    /// Before the container opens, attach the mirror observer so a CloudKit
    /// setup event is never missed. The phone is the process where 0xdead10cc
    /// was recorded; watch and TV keep unbracketed saves.
    private static func makeLibraryServices(
        settings: SettingsStore,
    ) -> (container: ModelContainer, store: LibraryStore) {
        let storeLock = StoreBackgroundAssertion.makeCoordinator()
        storeLock.observeMirrorEvents()
        let container = makeLibraryContainer(settings: settings, lockCoordinator: storeLock)
        storeLock.coversMirrorFollowUp = ShoutKitModelContainer.isCloudSyncActive
        storeLock.defersBackgroundSaves = ShoutKitModelContainer.isCloudSyncActive
        let store = LibraryStore(context: container.mainContext, lockCoordinator: storeLock)
        store.observeRemoteChanges()
        return (container, store)
    }
}
