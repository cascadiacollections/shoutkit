import DesignSystem
import Persistence
import Playback
import RadioDirectory
import SearchFeatureCore
import SwiftUI
import UIKit

public struct SearchView: View {
    @State private var viewModel: SearchViewModel
    @State private var isFilterSheetPresented = false
    /// Whether the genres past the first screenful are disclosed. Kept across
    /// a browse, so coming back from a genre found under "More Genres" returns
    /// to the list it was found in.
    @State private var isShowingAllGenres = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.playbackController) var playback
    @Environment(\.libraryStore) var library
    @Environment(\.displayScale) var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// Switching into the Search tab should drop the keyboard straight into the
    /// search field, matching Apple Music/Podcasts — nobody switches to Search
    /// to look at it.
    @FocusState private var isSearchFieldFocused: Bool
    /// Incremented only when the listener adds a favorite from this screen.
    /// Pow's glow watches this counter rather than `isFavorite`, so removing a
    /// favorite, switching stations, and iCloud sync do not replay it.
    @State var favoriteGlowTrigger = 0
    @State var favoriteGlowStationID: Station.ID?
    /// Bumped by the caller when the Search tab is re-tapped while already
    /// selected, so re-selecting Search also refocuses the field — `onAppear`
    /// alone only covers the first switch into this tab.
    private let reactivationToken: Int

    public init(viewModel: @autoclosure @escaping () -> SearchViewModel, reactivationToken: Int = 0) {
        _viewModel = State(wrappedValue: viewModel())
        self.reactivationToken = reactivationToken
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: ShoutKitSpacing.medium) {
                if showsInlineFilterControl {
                    SearchFilterBar(
                        activeCount: ActiveFilterCount.of(viewModel.filters),
                        onOpen: { isFilterSheetPresented = true },
                        onClear: { viewModel.clearFilters() },
                    )
                }
                content
            }
            .padding(.horizontal, ShoutKitSpacing.medium)
            .padding(.vertical, ShoutKitSpacing.medium)
        }
        // The genres, the spinner and each set of results open from the top.
        .keepsScrollPlace(by: Station.ID.self, startingOverOn: viewModel.phase)
        .background(Color.shoutKitBackground)
        // As on Listen Now: keeps the bars' labels off the artwork.
        .bottomBarScrim()
        .searchable(text: $viewModel.query, prompt: "Stations, genres")
        .searchFocused($isSearchFieldFocused)
        .onAppear {
            isSearchFieldFocused = true
        }
        .onChange(of: reactivationToken) { _, _ in
            isSearchFieldFocused = true
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.retryAfterReturning()
            }
        }
        .task {
            await viewModel.loadGenres()
        }
        .toolbar {
            if showsInlineFilterControl == false {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isFilterSheetPresented = true
                    } label: {
                        Image(systemName: viewModel.filters.normalized.isActive
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel(String(localized: "Search Filters", bundle: .module))
                }
            }
        }
        .sheet(isPresented: $isFilterSheetPresented) {
            SearchFilterSheet(filters: $viewModel.filters) {
                viewModel.clearFilters()
            }
        }
    }

    /// Where the filter control lives: in the content on a phone and in any
    /// compact-width window, in the navigation bar otherwise.
    ///
    /// The bar is the conventional place and it is where the control was. But
    /// this tab focuses its search field as it appears, and on iPhone the
    /// navigation bar's items are not on screen while the field is active, so
    /// the filters could not be opened at all (`SearchFilterBar`). An iPad at
    /// regular width keeps the button in its bar, exactly as it was. One of
    /// the two is shown, never both.
    ///
    /// The idiom is asked as well as the size class because the largest
    /// iPhones are regular width in landscape and are still phones.
    private var showsInlineFilterControl: Bool {
        UIDevice.current.userInterfaceIdiom == .phone || horizontalSizeClass == .compact
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .idle:
            browseGenres
        case .searching:
            ProgressView("Searching")
                .frame(maxWidth: .infinity, minHeight: 200)
        case let .results(stations):
            resultsList(stations)
        case .empty:
            emptyStateView
        case let .failed(error):
            DirectoryUnavailableView(
                title: String(localized: "Search Unavailable", bundle: .module),
                error: error,
                minHeight: 200,
            ) {
                viewModel.retry()
            }
        }
    }

    /// The directory's tags are curated on the way to the screen, not in the
    /// view model: `genres` stays what the directory said, and what to draw
    /// from it is this view's question. `GenreCuration` says what is dropped
    /// and why.
    @ViewBuilder
    private var browseGenres: some View {
        let curated = GenreCuration.curate(viewModel.genres)
        if curated.isEmpty {
            if let error = viewModel.genreLoadError {
                DirectoryUnavailableView(
                    title: String(localized: "Couldn't Load Genres", bundle: .module),
                    error: error,
                ) {
                    Task { await viewModel.loadGenres() }
                }
            } else {
                ContentUnavailableView(
                    "Find your sound",
                    systemImage: "magnifyingglass",
                    description: Text("Search for stations by name or genre."),
                )
                .frame(maxWidth: .infinity, minHeight: 240)
            }
        } else {
            SectionHeaderView(String(localized: "Browse by Genre", bundle: .module))
            GenreChips(
                genres: curated.visible(showingAll: isShowingAllGenres),
                selected: viewModel.activeGenre,
                // The last item of the run, not a line of text under it:
                // "More Genres" was a 16 pt link with no target of its own.
                disclosure: curated.remainder.isEmpty ? nil : GenreDisclosure(isExpanded: isShowingAllGenres) {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                        isShowingAllGenres.toggle()
                    }
                },
            ) { genre in
                // The tag is what is browsed; the label is what the field
                // shows, so it reads as the chip that was tapped.
                viewModel.selectGenre(genre.genre, label: genre.label)
            }
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if viewModel.filters.normalized.isActive {
            ContentUnavailableView {
                Label(
                    String(localized: "No matching stations", bundle: .module),
                    systemImage: "line.3.horizontal.decrease.circle",
                )
            } description: {
                Text(
                    String(
                        format: String(localized: "Active filters: %@", bundle: .module),
                        activeFilterSummary,
                    ),
                )
            } actions: {
                // The bar above already has this button on a phone. Two
                // "Clear Filters" on one screen is one too many for VoiceOver
                // and for anything that finds controls by name.
                if showsInlineFilterControl == false {
                    Button(String(localized: "Clear Filters", bundle: .module)) {
                        viewModel.clearFilters()
                    }
                }
            }
        } else {
            ContentUnavailableView.search
        }
    }

    private var activeFilterSummary: String {
        let filters = viewModel.filters.normalized
        var parts: [String] = []
        if let bitrateMin = filters.bitrateMin {
            parts.append(
                String(
                    format: String(localized: "%d kbps or higher", bundle: .module),
                    bitrateMin,
                ),
            )
        }
        if let bitrateMax = filters.bitrateMax {
            parts.append(
                String(
                    format: String(localized: "%d kbps or lower", bundle: .module),
                    bitrateMax,
                ),
            )
        }
        if let tag = filters.tag {
            parts.append(
                String(
                    format: String(localized: "Tag: %@", bundle: .module),
                    tag,
                ),
            )
        }
        if let countryCode = filters.countryCode {
            parts.append(
                String(
                    format: String(localized: "Country: %@", bundle: .module),
                    countryCode,
                ),
            )
        }
        return parts.joined(separator: ", ")
    }
}
