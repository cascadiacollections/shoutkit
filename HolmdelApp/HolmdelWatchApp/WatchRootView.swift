import Persistence
import Playback
import RadioDirectory
import SwiftData
import SwiftUI

struct WatchRootView: View {
    @Environment(\.playbackController) private var playback
    @Environment(\.settingsStore) private var settings
    @Query(sort: \RecentStation.playedAt, order: .reverse) private var recents: [RecentStation]
    @State private var syncStatus: CloudSyncStatus?

    var body: some View {
        List {
            Section {
                Button {
                    playLastStation()
                } label: {
                    Label(latestRecent?.name ?? "Play Last Station", systemImage: "play.circle.fill")
                }
                .disabled(latestRecent == nil)
            } footer: {
                if latestRecent == nil {
                    Text("Recent stations appear here after your first play.")
                }
            }

            Section("Now Playing") {
                if let playback, let station = playback.currentStation {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(station.name)
                            .font(.headline)
                        Text(trackLine(playback) ?? station.displayGenre)
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        HStack {
                            Button(isPlaying(playback) ? "Pause" : "Play") {
                                playback.togglePlayPause()
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Stop", systemImage: "stop.fill") {
                                playback.stop()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                } else {
                    Text("Nothing playing right now.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Recent Stations") {
                if recentStations.isEmpty {
                    Text("No recent stations yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recentStations, id: \.stationID) { recent in
                        Button {
                            playback?.toggle(recent.station)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(recent.name)
                                        .font(.headline)
                                        .lineLimit(1)
                                    Text(recent.station.displayGenre)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: symbolName(for: recent.station))
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }

            iCloudSection
        }
        .navigationTitle("ShoutKit")
    }

    /// The watch has no Settings screen, so the one setting it needs lives at
    /// the bottom of the list, with a line saying whether sync is running in
    /// this launch.
    @ViewBuilder
    private var iCloudSection: some View {
        if let settings {
            Section {
                Toggle(
                    "Sync with iCloud",
                    isOn: Binding(
                        get: { settings.isICloudSyncEnabled },
                        set: { settings.isICloudSyncEnabled = $0 },
                    ),
                )
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("""
                    Shares favorites and recent stations with your other devices. \
                    Takes effect the next time you open ShoutKit.
                    """)
                    if let syncStatusText {
                        Text(syncStatusText)
                    }
                }
            }
            .task {
                syncStatus = await CloudSyncStatus.current(requestedAtLaunch: settings.isICloudSyncEnabledAtLaunch)
            }
        }
    }

    private var syncStatusText: String? {
        switch syncStatus {
        case .syncing: "Syncing with iCloud."
        case .signedOut: "Not syncing: this Apple Watch is not signed in to iCloud."
        case .unavailable: "Not syncing: iCloud is not available to this copy of ShoutKit."
        case nil: nil
        }
    }

    private var latestRecent: RecentStation? {
        recents.first
    }

    /// One row per station: iCloud can deliver a second row for a station
    /// before the duplicate merge runs, and the list is keyed by station.
    private var recentStations: [RecentStation] {
        var seen = Set<String>()
        return Array(recents.filter { seen.insert($0.stationID).inserted }.prefix(10))
    }

    private func playLastStation() {
        guard let station = latestRecent?.station, let playback else {
            WatchAppDependencies.playLastStation()
            return
        }

        switch playback.phase(for: station) {
        case .playing, .loading:
            break
        case .paused, .failed:
            playback.resume()
        case .idle:
            playback.play(station, trigger: .watch)
        }
    }

    private func symbolName(for station: Station) -> String {
        guard let playback else { return "play.fill" }
        switch playback.phase(for: station) {
        case .loading:
            return "waveform"
        case .playing:
            return "pause.fill"
        case .paused, .failed, .idle:
            return "play.fill"
        }
    }

    private func trackLine(_ playback: PlaybackController) -> String? {
        guard let track = playback.nowPlaying, let title = track.title else { return nil }
        if let artist = track.artist {
            return "\(title) — \(artist)"
        }
        return title
    }

    private func isPlaying(_ playback: PlaybackController) -> Bool {
        if case .playing = playback.state {
            return true
        }
        return false
    }
}

#Preview {
    NavigationStack {
        WatchRootView()
    }
}
