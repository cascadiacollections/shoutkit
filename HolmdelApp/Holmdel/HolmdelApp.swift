import AppIntents
import DesignSystem
import Persistence
import Playback
import RadioDirectory
import SwiftData
import SwiftUI

@main
struct HolmdelApp: App {
    @Environment(\.scenePhase) private var scenePhase

    private let backgroundRefresh = BackgroundRefreshController()
    private let services: AppServices

    init() {
        services = AppDependencies.bootstrap()
        backgroundRefresh.register()
        // Kick App Shortcuts registration immediately; bootstrap() follows with
        // a second refresh after Spotlight indexing completes so Shortcuts
        // search and Siri both see the same station set.
        HolmdelShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            RootView(
                launchRouter: services.stationLaunchRouter,
                welcomeGenreRouter: services.welcomeGenreRouter,
                isPersistentStoreAvailable: services.isPersistentStoreAvailable,
            )
            // Use `.modelContext` instead of `.modelContainer`: the container
            // modifier resets `mainContext.autosaveEnabled` back to `true`,
            // which can start unbracketed SQLite writes during suspension.
            .modelContext(services.container.mainContext)
            .libraryStore(services.libraryStore)
            .playbackController(services.playbackController)
            .sleepTimer(services.sleepTimer)
            .settingsStore(services.settingsStore)
            .tint(.shoutKitAccent)
            .onChange(of: services.settingsStore.isDiagnosticsSharingEnabled) { _, _ in
                services.diagnosticsService.refreshSubscription()
            }
            .onOpenURL { url in
                // Welcome genre links are not station routes. Handle them first
                // so a chip preset is never parsed as a station.
                if services.welcomeGenreRouter.open(url: url) {
                    return
                }
                services.stationLaunchRouter.open(url: url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                services.libraryStore.noteScenePhaseForLock()
                if newPhase == .background {
                    backgroundRefresh.schedule()
                }
            }
        }
    }
}
