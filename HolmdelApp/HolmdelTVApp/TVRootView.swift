import AudioLevelsUI
import Persistence
import Playback
import RadioDirectory
import SwiftData
import SwiftUI

/// The Listen tab: a now-playing banner over horizontal station shelves for
/// Favorites, Recent Stations and Popular Stations.
///
/// Written for the focus engine rather than adapted from the phone: no `List`, no
/// `NavigationStack` drill-down, and nothing that depends on a gesture. Every control
/// is a `Button` inside a `.focusSection()`, so the Siri Remote's directional pad
/// reaches all of them and tvOS draws the focus effect itself. Shelves scroll
/// horizontally because that is the direction the remote's swipe maps to, and the
/// vertical axis moves between shelves.
struct TVRootView: View {
    @Environment(\.playbackController) private var playback
    @Environment(\.tvDirectory) private var directory
    @Environment(\.libraryStore) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \FavoriteStation.sortIndex) private var favorites: [FavoriteStation]
    @Query(sort: \RecentStation.playedAt, order: .reverse) private var recents: [RecentStation]

    @State private var topStations: [Station] = []
    @State private var loadFailure: String?
    @State private var isLoading = true

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 48) {
                nowPlayingBanner
                    .focusSection()

                if !favorites.isEmpty {
                    shelf(title: "Favorites", stations: Self.distinct(favorites.map(\.station)))
                        .focusSection()
                }

                if !recentStations.isEmpty {
                    shelf(title: "Recent Stations", stations: recentStations)
                        .focusSection()
                }

                topStationsShelf
                    .focusSection()

                TVICloudToggle()
                    .focusSection()
            }
            .padding(60)
        }
        .task { await loadTopStations() }
        // A shelf that failed offline stayed failed for as long as the app
        // lived; the TV keeps it in memory for days (bauhaus-tv#11).
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, loadFailure != nil else { return }
            Task { await loadTopStations() }
        }
    }

    // MARK: - Now playing

    private var nowPlayingBanner: some View {
        HStack(alignment: .top, spacing: 40) {
            TVStationArtwork(station: playback?.currentStation, size: 220)

            VStack(alignment: .leading, spacing: 16) {
                Text(playback?.currentStation?.name ?? "ShoutKit")
                    .font(.largeTitle.weight(.semibold))
                    .lineLimit(2)

                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                if let playback, playback.currentStation != nil {
                    levelMeter(playback)
                    transportControls(playback)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// The live level meter, the same MIT `AudioLevelsUI` view and 24-band
    /// stream as the iPhone's Now Playing, scaled for the ten-foot screen.
    @ViewBuilder
    private func levelMeter(_ playback: PlaybackController) -> some View {
        if playback.supportsAudioLevels {
            LiveAudioLevelsView(isActive: isPlaying(playback), barSpacing: 6, minimumBarHeight: 6) {
                playback.audioLevels()
            }
            .frame(width: 520, height: 64)
            .foregroundStyle(.tint)
        }
    }

    private func transportControls(_ playback: PlaybackController) -> some View {
        HStack(spacing: 24) {
            Button {
                playback.togglePlayPause()
            } label: {
                Label(
                    isPlaying(playback) ? "Pause" : "Play",
                    systemImage: isPlaying(playback) ? "pause.fill" : "play.fill",
                )
            }

            Button {
                playback.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }

            if let library, let station = playback.currentStation {
                TVFavoriteButton(station: station, library: library)
            }
        }
        .padding(.top, 8)
    }

    /// The current track, once ICY metadata arrives from
    /// `AudioStreamingPlaybackEngine`. Genre is the fallback rather than the norm: a
    /// station may send no metadata at all, and the first title lands a beat after
    /// playback starts, so this line has to read sensibly with `nowPlaying` still nil.
    private var subtitle: String {
        guard let playback, let station = playback.currentStation else {
            return "Pick a station to start listening."
        }
        if let track = playback.nowPlaying, let title = track.title {
            if let artist = track.artist {
                return "\(title) — \(artist)"
            }
            return title
        }
        return station.displayGenre
    }

    // MARK: - Shelves

    @ViewBuilder
    private var topStationsShelf: some View {
        if isLoading {
            shelfPlaceholder(title: "Popular Stations", message: "Loading stations…")
        } else if let loadFailure {
            shelfPlaceholder(title: "Popular Stations", message: loadFailure)
        } else if topStations.isEmpty {
            shelfPlaceholder(title: "Popular Stations", message: "No stations found.")
        } else {
            shelf(title: "Popular Stations", stations: topStations)
        }
    }

    private func shelf(title: String, stations: [Station]) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title)
                .font(.title2.weight(.semibold))

            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(stations, id: \.id) { station in
                        TVStationCard(station: station)
                    }
                }
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
        }
    }

    private func shelfPlaceholder(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title)
                .font(.title2.weight(.semibold))
            Text(message)
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Data

    private var recentStations: [Station] {
        Self.distinct(recents.prefix(10).map(\.station))
    }

    /// One card per station. iCloud can deliver a second row for a station
    /// before the duplicate merge runs, and two cards with one `ForEach` id
    /// make SwiftUI's identity (and so the focus engine) undefined.
    private static func distinct(_ stations: [Station]) -> [Station] {
        var seen = Set<Station.ID>()
        return stations.filter { seen.insert($0.id).inserted }
    }

    private func loadTopStations() async {
        guard let directory else {
            isLoading = false
            return
        }
        do {
            topStations = try await directory.topStations(limit: 30)
            loadFailure = nil
        } catch {
            loadFailure = error.localizedDescription
        }
        isLoading = false
    }

    private func isPlaying(_ playback: PlaybackController) -> Bool {
        if case .playing = playback.state {
            return true
        }
        return false
    }
}

/// The TV app has no Settings screen, so the one setting it needs sits under
/// the shelves.
///
/// Below the switch is a line saying whether sync is actually running. The
/// switch only records a wish: an unsigned build never asks for sync, a failed
/// open falls back to a local store, and a TV with no iCloud account syncs
/// nothing, all without an error anyone would see.
private struct TVICloudToggle: View {
    @Environment(\.settingsStore) private var settings
    @State private var status: CloudSyncStatus?

    var body: some View {
        if let settings {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(
                    "Sync with iCloud",
                    isOn: Binding(
                        get: { settings.isICloudSyncEnabled },
                        set: { settings.isICloudSyncEnabled = $0 },
                    ),
                )
                .frame(maxWidth: 700)
                Text("""
                Shares favorites and recent stations with your other devices. \
                Takes effect the next time you open ShoutKit.
                """)
                .font(.footnote)
                .foregroundStyle(.secondary)
                if let statusText {
                    Text(statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .task {
                status = await CloudSyncStatus.current(requestedAtLaunch: settings.isICloudSyncEnabledAtLaunch)
            }
        }
    }

    private var statusText: String? {
        switch status {
        case .syncing: "Syncing with iCloud."
        case .signedOut: "Not syncing: sign in to iCloud in Settings on this Apple TV."
        case .unavailable: "Not syncing: iCloud is not available to this copy of ShoutKit."
        case nil: nil
        }
    }
}
