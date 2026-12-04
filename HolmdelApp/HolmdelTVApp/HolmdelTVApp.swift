import Persistence
import Playback
import RadioDirectory
import SwiftUI

@main
struct HolmdelTVApp: App {
    private let services: TVAppServices

    init() {
        services = TVAppDependencies.bootstrap()
    }

    var body: some Scene {
        WindowGroup {
            TVTabs()
                .modelContainer(services.container)
                .libraryStore(services.libraryStore)
                .playbackController(services.playbackController)
                .settingsStore(services.settingsStore)
                .environment(\.tvDirectory, services.directory)
        }
    }
}

/// Listen and Search, as the tab bar tvOS draws along the top edge. Search
/// takes the system's search role so it gets the magnifying glass and sits
/// where the platform puts it.
private struct TVTabs: View {
    var body: some View {
        TabView {
            Tab("Listen", systemImage: "dot.radiowaves.left.and.right") {
                TVRootView()
            }
            Tab(role: .search) {
                TVSearchView()
            }
        }
    }
}

extension EnvironmentValues {
    // The station directory, injected the same way `Playback` and `Persistence`
    // inject theirs. Local to this target: the phone app reaches its directory
    // through the `Features/*` view models, which the tvOS MVP does not link.
    @Entry var tvDirectory: any RadioDirectoryProviding?
}
