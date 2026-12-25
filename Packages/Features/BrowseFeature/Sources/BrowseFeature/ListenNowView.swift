import BrowseFeatureCore
import DesignSystem
import Persistence
import Playback
import RadioDirectory
import SwiftData
import SwiftUI

/// The home surface: what you just played, what that suggests, and what's
/// popular right now — personal content first, the directory underneath.
///
/// This is the app's only discovery screen. It used to share the job with a
/// Browse tab that showed the *same* `topStations` fetch as a carousel and then
/// again as a grid, one tap away; the two are one surface now, and the popular
/// carousel and the station list below it are disjoint slices of the same list
/// rather than the same ten stations twice.
public struct ListenNowView: View {
    @State private var viewModel: BrowseViewModel
    @Environment(\.playbackController) private var playback
    @Environment(\.libraryStore) private var library
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // See `RecentlyPlayedTeaserState` (Persistence) for the no-backfill dismiss logic.
    @State private var recentlyPlayedTeaser = RecentlyPlayedTeaserState()
    @State private var dismissUndo: DismissUndo?
    @State private var dismissUndoExpiryTask: Task<Void, Never>?
    /// Incremented only when the listener adds a favorite from this screen.
    /// Pow's glow watches this counter rather than `isFavorite`, so removing a
    /// favorite, switching stations, and iCloud sync do not replay it.
    @State private var favoriteGlowTrigger = 0
    @State private var favoriteGlowStationID: Station.ID?
    /// Keeps the shelf's stations out of the popular grid below it. Settled
    /// only when the grid is not being touched; `PopularStationsFilter` says why.
    @State private var popularFilter = PopularStationsFilter()

    private struct DismissUndo {
        let stationID: Station.ID
        let stationName: String
        let restoreIndex: Int
    }

    @Query(sort: \RecentStation.playedAt, order: .reverse)
    private var recents: [RecentStation]

    public init(
        viewModel: @autoclosure @escaping () -> BrowseViewModel = BrowseViewModel(),
    ) {
        _viewModel = State(wrappedValue: viewModel())
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: ShoutKitSpacing.large) {
                content
            }
            .padding(.horizontal, ShoutKitSpacing.medium)
            .padding(.vertical, ShoutKitSpacing.medium)
        }
        .keepsScrollPlace(by: Station.ID.self)
        .background(Color.shoutKitBackground)
        // Content dissolves under the toolbar's glass rather than colliding
        // with a hard edge. `.soft` because what scrolls under this bar is
        // full-bleed artwork, which a hard cut slices visibly.
        .scrollEdgeEffectStyle(.soft, for: .top)
        // The mini-player and the tab bar are glass over whatever scrolls
        // under them; this keeps their labels off the artwork.
        .bottomBarScrim()
        .task { await viewModel.refresh() }
        .refreshable {
            await viewModel.refresh(source: .userInitiated)
            settlePopularFilter()
        }
        // Each return to this tab, which is when a station played from the
        // grid last time leaves it for the shelf.
        .onAppear { settlePopularFilter() }
        // The popular grid is off screen on both sides of this change, and a
        // station played from a genre's grid should not be under the shelf
        // twice when "All Stations" brings the popular one back.
        .onChange(of: viewModel.selectedGenre) { settlePopularFilter() }
        // Crossing into the accessibility sizes changes how many stations the
        // shelf shows, and swaps the grid for rows anyway.
        .onChange(of: dynamicTypeSize.isAccessibilitySize) { settlePopularFilter() }
        // A load that failed offline is retried on the way back, which is also
        // how the app returns from turning Wi-Fi back on (bauhaus-tv#11).
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            settlePopularFilter()
            Task { await viewModel.retryAfterReturning() }
        }
        .onChange(of: recents.map(\.stationID), initial: true) { oldIDs, newIDs in
            recentlyPlayedTeaser.sync(withVisibleIDsNewestFirst: visibleRecents.map(\.typedStationID))
            // Equal only on the initial call, which is the shelf's first
            // contents. Every later call is a play or a sync arriving, and a
            // play may have come from the grid.
            if oldIDs == newIDs {
                settlePopularFilter()
            }
        }
        // A safe-area inset rather than an overlay: as an overlay the banner
        // rendered *under* the tab bar's mini-player accessory, which is exactly
        // where the bottom of this screen already is.
        .safeAreaInset(edge: .bottom) { dismissUndoBanner }
        .animation(.default, value: dismissUndo?.stationID)
    }

    /// The banner is glass, so it should form rather than arrive.
    ///
    /// It used to slide up from the bottom edge and cross-fade, which is a
    /// transition for an opaque panel: the capsule travelled across the screen
    /// as a half-transparent rectangle before settling. `.materialize` inside a
    /// `GlassEffectContainer` is the glass-native equivalent — it condenses into
    /// its capsule in place, which is what the system's own transient glass
    /// (the volume HUD, the AirPods banner) does.
    ///
    /// Under Reduce Transparency `GlassControlSurface` renders an opaque
    /// material instead of glass, and the transition is inert there — which is
    /// the correct outcome, not a gap: that setting exists to stop exactly this
    /// kind of motion-plus-translucency.
    @ViewBuilder
    private var dismissUndoBanner: some View {
        if let dismissUndo {
            GlassEffectContainer(spacing: 0) {
                GlassControlSurface(in: Capsule()) {
                    HStack(spacing: ShoutKitSpacing.small) {
                        Text(String(localized: "\(dismissUndo.stationName) removed", bundle: .module))
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer(minLength: ShoutKitSpacing.small)
                        Button(String(localized: "Undo", bundle: .module)) {
                            undoDismiss(dismissUndo)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, ShoutKitSpacing.small)
                }
                .glassEffectTransition(.materialize)
            }
            .padding(.horizontal, ShoutKitSpacing.medium)
            .padding(.bottom, ShoutKitSpacing.small)
        }
    }

    /// Recents dismissed from the Listen Now teaser but still present in
    /// `recents`, which remains the play record the Library's own list and the
    /// station ranking read (see `LibraryStore.hideFromListenNow`).
    private var visibleRecents: [RecentStation] {
        recents.filter { $0.isHiddenFromListenNow == false }
    }

    /// The shelf as drawn. The one list for the section, for the stations the
    /// popular grid leaves out, and for a dismissal's undo position, so the
    /// grid never hides a station on the strength of a shelf entry that is not
    /// on screen.
    private var displayedRecentStations: [RecentStation] {
        let shelf = shelfStations
        // Rows at the accessibility sizes, where each station adds to the
        // height over the popular rows: only the ones that were there when the
        // screen settled (`PopularStationsFilter.settledEntries`).
        return dynamicTypeSize.isAccessibilitySize
            ? popularFilter.settledEntries(of: shelf, id: \.typedStationID)
            : shelf
    }

    /// Every station the teaser holds, newest first.
    private var shelfStations: [RecentStation] {
        // Not `uniqueKeysWithValues`: since schema version 2 two rows can
        // share a station until they are merged (DECISIONS.md 2026-11-22).
        let byID = RecentStation.latestByStationID(recents)
        return recentlyPlayedTeaser.displayedIDs.compactMap { byID[$0] }
    }

    private static let largeTextRecentLimit = 4

    private func settlePopularFilter() {
        let shelf = shelfStations.map(\.typedStationID)
        // The shelf scrolls sideways through all of its stations; a column
        // cannot without pushing the directory off the screen, so it shows
        // the first few. The rest are in Favorites, under Recently Played.
        popularFilter.settle(
            shelf: dynamicTypeSize.isAccessibilitySize ? Array(shelf.prefix(Self.largeTextRecentLimit)) : shelf,
        )
    }

    /// A selected genre replaces the popular grid. Recently Played stays,
    /// because that list is the listener's own stations, not the directory's.
    @ViewBuilder
    private var content: some View {
        if let genre = viewModel.selectedGenre {
            recentlyPlayed
            ListenNowGenreSection(
                genre: genre,
                phase: viewModel.genrePhase,
                onShowAll: { viewModel.toggleGenreFilter(genre) },
                onRetry: { viewModel.reloadGenreFilter() },
                favoriteGlowTrigger: favoriteGlowTrigger,
                favoriteGlowStationID: favoriteGlowStationID,
                onToggleFavorite: toggleFavorite,
            )
        } else {
            unfilteredContent
        }
    }

    @ViewBuilder
    private var unfilteredContent: some View {
        switch viewModel.phase {
        case .loading:
            loadingState
        case .empty:
            ContentUnavailableView(
                String(localized: "Nothing here yet", bundle: .module),
                systemImage: "dot.radiowaves.left.and.right",
                description: Text(String(localized: "Pull to refresh or try again soon.", bundle: .module)),
            )
            .frame(maxWidth: .infinity, minHeight: 260)
        case let .failed(error):
            DirectoryUnavailableView(
                title: String(localized: "Directory Unavailable", bundle: .module),
                error: error,
                minHeight: 260,
            ) {
                Task { await viewModel.refresh(source: .userInitiated) }
            }
        case let .loaded(loaded):
            SavedStationsNotice(origin: loaded.origin, refreshError: viewModel.refreshError)

            recentlyPlayed

            popularStations(loaded)
        }
    }

    private var loadingState: some View {
        VStack(spacing: ShoutKitSpacing.medium) {
            ProgressView()
            Text(String(localized: "Tuning in…", bundle: .module))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
    }

    private var recentlyPlayed: some View {
        let displayed = displayedRecentStations
        return ListenNowRecentsSection(
            displayed: displayed,
            favoriteGlowTrigger: favoriteGlowTrigger,
            favoriteGlowStationID: favoriteGlowStationID,
            onToggleFavorite: toggleFavorite,
            onDismiss: { dismissRecent(station: $0, in: displayed) },
        )
    }

    /// Resolves the station back to its position in the displayed shelf, so an
    /// undo can put it back where it was rather than at the front.
    private func dismissRecent(station: Station, in displayed: [RecentStation]) {
        guard let index = displayed.firstIndex(where: { $0.typedStationID == station.id }) else { return }
        dismissRecent(
            stationID: station.id,
            stationName: displayed[index].name,
            at: index,
        )
    }

    private func dismissRecent(stationID: Station.ID, stationName: String, at index: Int) {
        // A soft hide, not `removeRecent` — dismissing a card from this teaser
        // is not "forget I played this". The play record stays intact for the
        // Library's Recently Played list and for `rankedStations`, which feeds
        // CarPlay and the quick-play widget.
        library?.hideFromListenNow(stationID: stationID)
        // Removed here too (not just left to the query refresh) so the slot
        // doesn't backfill from `recents` — dismissing shrinks the list.
        recentlyPlayedTeaser.remove(stationID)
        popularFilter.dismiss(stationID)
        presentDismissUndo(stationID: stationID, stationName: stationName, restoreIndex: index)
    }

    private func presentDismissUndo(stationID: Station.ID, stationName: String, restoreIndex: Int) {
        dismissUndo = DismissUndo(stationID: stationID, stationName: stationName, restoreIndex: restoreIndex)
        // Cancel-and-replace rather than matching on stationID at expiry: a
        // dismiss → undo → re-dismiss of the *same* station within the window
        // would otherwise let the stale timer clear the fresh banner early.
        dismissUndoExpiryTask?.cancel()
        dismissUndoExpiryTask = Task {
            guard (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            dismissUndo = nil
        }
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

    private func undoDismiss(_ undo: DismissUndo) {
        library?.unhideFromListenNow(stationID: undo.stationID)
        recentlyPlayedTeaser.restore(undo.stationID, at: undo.restoreIndex)
        popularFilter.restore(undo.stationID)
        dismissUndoExpiryTask?.cancel()
        dismissUndo = nil
    }
}

// MARK: - Popular stations

extension ListenNowView {
    /// Every popular station the shelf above is not already showing, as one
    /// poster grid.
    ///
    /// This was a ten-card carousel above a list of rows holding the *rest* of
    /// the same fetch — disjoint slices, so nothing appeared twice, but two
    /// different shapes for one list. The split asked the reader to understand
    /// that the horizontal strip and the vertical list were the same kind of
    /// thing, and it capped the artwork on the larger half at a 56 pt row
    /// thumbnail. One grid says it once, and gives every station the same
    /// poster the top ten used to get to themselves.
    private func popularStations(_ loaded: BrowseContent) -> some View {
        let shelf = displayedRecentStations.map(\.typedStationID)
        // One array for the tiles and for their prefetch: the prefetch reads
        // ahead by index, so a different list would warm the wrong artwork.
        let stations = popularFilter.stations(from: loaded.stations)
        return VStack(alignment: .leading, spacing: ShoutKitSpacing.small) {
            // A section header separates sections. When Recently Played is
            // absent — every fresh install — this is the only one, so the
            // header labels the whole screen directly under a title that
            // already did, and costs a bold line before any station.
            if shelf.isEmpty == false {
                SectionHeaderView(String(localized: "Popular Stations", bundle: .module))
            }
            if dynamicTypeSize.isAccessibilitySize {
                ListenNowStationRows(
                    stations: stations,
                    favoriteGlowTrigger: favoriteGlowTrigger,
                    favoriteGlowStationID: favoriteGlowStationID,
                    onToggleFavorite: toggleFavorite,
                    keepsScrollPlace: true,
                )
            } else {
                popularGrid(stations)
            }
        }
    }

    private func popularGrid(_ stations: [Station]) -> some View {
        LazyVGrid(columns: ShoutKitLayout.artworkColumns, spacing: ShoutKitSpacing.medium) {
            ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                StationCard(
                    station: station,
                    phase: playback?.phase(for: station) ?? .idle,
                    isFavorite: library?.isFavorite(station) ?? false,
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
                .prefetchStationArtwork(
                    after: index,
                    in: stations,
                    displayScale: displayScale,
                    // Tiles decode at poster size; prefetching at row size
                    // would warm a cache entry the tile never reads.
                    maxPixelSize: StationArtworkView.posterPixelSize(displayScale: displayScale),
                )
            }
        }
        .scrollPlaceTargets()
    }
}
