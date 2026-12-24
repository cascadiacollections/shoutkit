import DesignSystem
import LibraryFeatureCore
import Persistence
import Playback
import Pow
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(sort: \FavoriteStation.sortIndex, order: .forward)
    private var favorites: [FavoriteStation]

    @Query(sort: \RecentStation.playedAt, order: .reverse)
    private var recents: [RecentStation]

    @Query(sort: \RecentlyHeardTrack.heardAt, order: .reverse)
    private var recentlyHeardTracks: [RecentlyHeardTrack]

    @State private var topTracksTimeframe: TopTracksTimeframe = .week
    @State private var isAddingStation = false
    /// Incremented only when the listener adds a favorite from this screen.
    /// Pow's glow watches this counter rather than `isFavorite`, so removing a
    /// favorite, switching stations, and iCloud sync do not replay it.
    @State private var favoriteGlowTrigger = 0
    @State private var favoriteGlowStationID: Station.ID?
    /// Incremented only after Add Station by URL saves a new favorite.
    @State private var addStationGlowTrigger = 0
    /// Set only after Add Station by URL saves a new favorite.
    @State private var addStationToastMessage: String?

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
                        // No header. This section is always the first one,
                        // directly under a large title that already says
                        // "Favorites", so a header repeated the title one line
                        // below it. The title is the pane's accessibility
                        // heading, and the sections after this one keep their
                        // headers, so the headings rotor still lands on each
                        // group: these rows are the ones under the title.
                        Section {
                            ForEach(favorites) { favorite in
                                row(for: favorite.station, showsFavoriteBadge: false)
                            }
                            .onDelete(perform: deleteFavorites)
                            .onMove(perform: moveFavorites)
                        }
                    }

                    if recents.isEmpty == false {
                        Section {
                            ForEach(recents.prefix(LibraryListEditing.recentDisplayLimit)) { recent in
                                row(for: recent.station, showsFavoriteBadge: true)
                            }
                            .onDelete(perform: deleteRecents)
                        } header: {
                            sectionHeader(String(localized: "Recently Played", bundle: .module))
                        }
                    }

                    if recentlyHeardTracks.isEmpty == false {
                        Section {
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
                        } header: {
                            sectionHeader(String(localized: "Top Tracks", bundle: .module))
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
                .listSectionSpacing(.compact)
                // The grouped list opens with a form's gap above its first
                // card: 35 pt of nothing under the title, on the screen whose
                // job is to put the usual stations under the thumb.
                .contentMargins(.top, ShoutKitSpacing.small, for: .scrollContent)
                .scrollEdgeEffectStyle(.soft, for: .top)
                // As on Listen Now: keeps the bars' labels off the artwork.
                .bottomBarScrim()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isAddingStation = true
                } label: {
                    Label(String(localized: "Add Station by URL", bundle: .module), systemImage: "plus")
                }
                .changeEffect(
                    .glow(color: .shoutKitHighlight),
                    value: addStationGlowTrigger,
                    isEnabled: reduceMotion == false,
                )
                .confirmationSparkle(
                    trigger: addStationGlowTrigger,
                    color: .shoutKitHighlight,
                    reduceMotion: reduceMotion,
                )
            }
            if favorites.isEmpty == false || recents.isEmpty == false {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
        }
        .sheet(isPresented: $isAddingStation) {
            AddCustomStationView(
                existingStreamURLs: Set(favorites.compactMap(\.streamURLString)),
                onAdded: playAddStationConfirmation,
            )
        }
        .background(Color.shoutKitBackground)
        .confirmationToast(message: $addStationToastMessage, reduceMotion: reduceMotion)
    }

    /// Station rows sit flush in their section's card, one after another with
    /// the list's own separators between them, which is what the Top Tracks
    /// rows below them already did.
    ///
    /// Each row used to float as its own card: a clear row background and 4 pt
    /// above and below, so a 68 pt row took 76 pt and the screen held two
    /// kinds of list. `StationRow` draws no card of its own here: the list's
    /// row is the surface, and the station that is playing is marked by its
    /// tinted name and the indicator on its trailing edge. It used to carry a
    /// tinted card as well, inset 4 pt in the list's own, which left a sliver
    /// of white round it and, with the same station in Recently Played below,
    /// put two tinted slabs on one screen.
    private static let stationRowInsets = EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)

    /// The header Listen Now's sections have, on the same margin. The
    /// grouped list's own is small grey capitals inset over the card, the
    /// style of a settings form: "Recently Played" was one thing on Listen
    /// Now and another here.
    private func sectionHeader(_ title: String) -> some View {
        SectionHeaderView(title)
            // A list header's foreground is the grey of a form's caption, and
            // the header view's own `.primary` is a level of that grey. This
            // makes it a level of the label colour instead.
            .foregroundStyle(Color.primary)
            .textCase(nil)
            .listRowInsets(EdgeInsets(
                top: ShoutKitSpacing.small,
                leading: 0,
                bottom: ShoutKitSpacing.extraSmall,
                trailing: 0,
            ))
    }

    /// - Parameter showsFavoriteBadge: Off in the Favorites section, where a
    ///   heart on every row says what the section already does. On in Recently
    ///   Played, where it tells a saved station from one that is not.
    private func row(for station: Station, showsFavoriteBadge: Bool) -> some View {
        StationRow(
            station: station,
            phase: playback?.phase(for: station) ?? .idle,
            isFavorite: library?.isFavorite(station) ?? false,
            showsFavoriteBadge: showsFavoriteBadge,
            showsCardBackground: false,
            onTap: { playback?.toggle(station) },
            onToggleFavorite: library.map { _ in { toggleFavorite(station) } },
        )
        .favoriteAddedGlow(
            trigger: favoriteGlowTrigger,
            isTarget: favoriteGlowStationID == station.id,
            reduceMotion: reduceMotion,
        )
        .confirmationSparkle(
            trigger: favoriteGlowTrigger,
            color: .shoutKitHighlight,
            isTarget: favoriteGlowStationID == station.id,
            reduceMotion: reduceMotion,
        )
        .listRowInsets(Self.stationRowInsets)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Favorites Yet", systemImage: "heart")
        } description: {
            // Says how a station gets here. It used to list what the tab holds,
            // which left the heart to be found by accident, and the only action
            // offered below is the one few listeners need.
            Text(String(
                localized: """
                Tap the heart in Now Playing, or touch and hold a station, to keep it here. \
                Stations you play and tracks you hear appear here too.
                """,
                bundle: .module,
            ))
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

    /// Toggles a favorite from a context menu or VoiceOver action. The glow
    /// fires only when that tap added a favorite.
    private func toggleFavorite(_ station: Station) {
        guard let library else { return }
        let becameFavorite = library.toggleFavorite(station)
        if FavoriteGlow.shouldPlay(becameFavorite: becameFavorite, reduceMotion: reduceMotion) {
            favoriteGlowStationID = station.id
            favoriteGlowTrigger += 1
        }
    }

    private func playAddStationConfirmation(_ stationName: String) {
        if AddStationGlow.shouldPlay(added: true, reduceMotion: reduceMotion) {
            addStationGlowTrigger += 1
        }
        if AddStationToast.shouldShow(added: true) {
            addStationToastMessage = AddStationToast.message(stationName: stationName)
        }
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
