import Persistence
import SwiftUI

/// The iCloud sync switch, and a row saying whether sync is running in this
/// launch (`CloudSyncStatus`). Its own file for the same reason as
/// `FavoritesBackupSection`: `SettingsView` is near SwiftLint's
/// `type_body_length` limit.
struct ICloudSyncSection: View {
    @Environment(\.settingsStore) private var settings
    @State private var status: CloudSyncStatus?

    var body: some View {
        if let settings {
            Section {
                Toggle(
                    "Sync with iCloud",
                    isOn: Binding(
                        get: { settings.isICloudSyncEnabled },
                        set: { settings.isICloudSyncEnabled = $0 },
                    ),
                )
                if let status {
                    LabeledContent("Status") { statusText(status) }
                }
            } header: {
                Text("iCloud")
            } footer: {
                Text("""
                Keeps your favorites, recently played stations and listening history the same on \
                your devices signed in to iCloud. They are stored in your own iCloud account, where \
                ShoutKit's developer cannot see them. A change here takes effect the next time you \
                open ShoutKit, and turning it off leaves what has already synced in iCloud.
                """)
            }
            .task {
                status = await CloudSyncStatus.current(requestedAtLaunch: settings.isICloudSyncEnabledAtLaunch)
            }
        }
    }

    private func statusText(_ status: CloudSyncStatus) -> Text {
        switch status {
        case .syncing: Text("Syncing")
        case .signedOut: Text("Not signed in to iCloud")
        case .unavailable: Text("Not available in this build")
        }
    }
}
