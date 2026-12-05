import DesignSystem
import LibraryFeatureCore
import Persistence
import Playback
import RadioDirectory
import SwiftData
import SwiftUI

/// The Favorites tab: favorited stations, recently played stations, and a
/// summary of the tracks heard across them. Backed by SwiftData; rows play
/// through the shared playback controller.
///
/// Three bounded sections and a drill-in, rather than four stacked lists. The
/// full track history — every track ever seen, growing without limit — sits
/// behind ``RecentlyHeardListView`` instead of below Top Tracks, which is the
/// summary of the same data.
public struct LibraryView: View {
    @Environment(\.playbackController) private var playback
    @Environment(\.libraryStore) private var library
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Query(sort: \FavoriteStation.sortIndex, order: .forward)
    private var favorites: [FavoriteStation]

    @Query(sort: \RecentStation.playedAt, order: .reverse)
    private var recents: [RecentStation]

    @Query(sort: \RecentlyHeardTrack.heardAt, order: .reverse)
    private var recentlyHeardTracks: [RecentlyHeardTrack]

    @State private var topTracksTimeframe: TopTracksTimeframe = .week
    @State private var isAddingStation = false

    public init() {}

    private var topTracks: [TopTrack] {
        TopTracksAggregator.aggregate(recentlyHeardTracks, timeframe: topTracksTimeframe)
    }

    public var body: some View {
        Group {
            if favorites.isEmpty, recents.isEmpty, recentlyHeardTracks.isEmpty {
                emptyState
            } else {
                List {
                    if favorites.isEmpty == false {
                        Section("Favorites") {
                            ForEach(favorites) { favorite in
                                row(for: favorite.station)
                            }
                            .onDelete(perform: deleteFavorites)
                            .onMove(perform: moveFavorites)
                        }
                    }

                    if recents.isEmpty == false {
                        Section("Recently Played") {
                            ForEach(recents.prefix(LibraryListEditing.recentDisplayLimit)) { recent in
                                row(for: recent.station)
                            }
                            .onDelete(perform: deleteRecents)
                        }
                    }

                    if recentlyHeardTracks.isEmpty == false {
                        Section(String(localized: "Top Tracks", bundle: .module)) {
                            Picker(String(localized: "Timeframe", bundle: .module), selection: $topTracksTimeframe) {
                                Text(String(localized: "This Week", bundle: .module)).tag(TopTracksTimeframe.week)
                                Text(String(localized: "This Month", bundle: .module)).tag(TopTracksTimeframe.month)
                                Text(String(localized: "All Time", bundle: .module)).tag(TopTracksTimeframe.allTime)
                            }
                            .pickerStyle(.segmented)
                            .listRowSeparator(.hidden)

                            if topTracks.isEmpty {
                                Text(String(localized: "No repeated tracks yet.", bundle: .module))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(topTracks) { track in
                                    topTrackRow(for: track)
                                }
                            }
                        }

                        Section {
                            NavigationLink {
                                RecentlyHeardListView()
                            } label: {
                                Label {
                                    Text(String(localized: "Recently Heard", bundle: .module))
                                } icon: {
                                    Image(systemName: "music.note.list")
                                }
                                .badge(recentlyHeardTracks.count)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollEdgeEffectStyle(.soft, for: .top)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isAddingStation = true
                } label: {
                    Label(String(localized: "Add Station by URL", bundle: .module), systemImage: "plus")
                }
            }
            if favorites.isEmpty == false || recents.isEmpty == false {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
        }
        .sheet(isPresented: $isAddingStation) {
            AddCustomStationView(existingStreamURLs: Set(favorites.compactMap(\.streamURLString)))
        }
        .background(Color.shoutKitBackground)
    }

    private func row(for station: Station) -> some View {
        StationRow(
            station: station,
            phase: playback?.phase(for: station) ?? .idle,
            isFavorite: library?.isFavorite(station) ?? false,
            onTap: { playback?.toggle(station) },
            onToggleFavorite: library.map { store in { store.toggleFavorite(station) } },
        )
        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
        .listRowBackground(Color.clear)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Favorites Yet", systemImage: "heart")
        } description: {
            Text("Favorites, recently played stations, and recently heard tracks appear here.")
        } actions: {
            Button(String(localized: "Add Station by URL", bundle: .module)) {
                isAddingStation = true
            }
        }
    }

    private func topTrackRow(for track: TopTrack) -> some View {
        let content = HStack(spacing: ShoutKitSpacing.small) {
            StationArtworkView(artworkURL: track.artworkURL, size: 44)
            VStack(alignment: .leading, spacing: ShoutKitSpacing.extraSmall) {
                Text(track.title)
                    .font(.headline)
                    .lineLimit(trackLineLimit)
                Text(track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(trackLineLimit)
            }
            Spacer()
            Text("\(track.playCount)×")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)

        return Group {
            if let url = track.appleMusicURL {
                Button {
                    openURL(url)
                } label: {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        }
    }

    /// Same rule as `StationRow`: one line at the standard sizes, wrapping at
    /// the accessibility sizes, where a 375 pt-wide iPhone SE leaves a track
    /// title a few glyphs between the artwork and the play count.
    private var trackLineLimit: Int {
        dynamicTypeSize.isAccessibilitySize ? 2 : 1
    }

    private func deleteRecents(at offsets: IndexSet) {
        let stationIDs = LibraryListEditing.stationIDsForRecentDeletion(
            recentStationIDsNewestFirst: recents.map(\.stationID),
            offsets: offsets,
        )
        for stationID in stationIDs {
            library?.removeRecent(stationID: Station.ID(rawValue: stationID))
        }
    }

    private func deleteFavorites(at offsets: IndexSet) {
        let stationIDs = LibraryListEditing.stationIDsForFavoriteDeletion(
            favoriteStationIDs: favorites.map(\.stationID),
            offsets: offsets,
        )
        for stationID in stationIDs {
            library?.removeFavorite(stationID: Station.ID(rawValue: stationID))
        }
    }

    private func moveFavorites(from source: IndexSet, to destination: Int) {
        library?.moveFavorites(favorites, from: source, to: destination)
    }
}
