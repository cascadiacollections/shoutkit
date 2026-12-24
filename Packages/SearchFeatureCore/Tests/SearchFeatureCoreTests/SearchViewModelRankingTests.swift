import Observation
import RadioDirectory
@testable import SearchFeatureCore
import Testing

/// Where ``SearchResultRanking`` is applied and where it is not: a typed
/// query is ranked before it is published, a genre chip is left in the
/// directory's order.
@MainActor
struct SearchViewModelRankingTests {
    /// The directory's order: a keyword list first, then two stations called
    /// jazz with one that is not between them.
    static let directoryOrder: [Station] = [
        .fixture(id: "list", name: "Chillout Lounge - Ambient, Deep House, Balearic, Smooth Jazz"),
        .fixture(id: "sakura", name: "Jazz Sakura"),
        .fixture(id: "bluenote", name: "Blue Note Radio"),
        .fixture(id: "instrumental", name: "Instrumental Jazz"),
    ]

    /// The same stations as a name search for "jazz" should show them.
    static let rankedForJazz: [Station] = [
        directoryOrder[1], directoryOrder[3], directoryOrder[0], directoryOrder[2],
    ]

    @Test func `a typed query shows name matches first`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success(Self.directoryOrder))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.query = "jazz"
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }

        #expect(viewModel.phase == .results(Self.rankedForJazz))
    }

    /// The field holds "Jazz" here too, and the same list comes back. Every
    /// one of a genre's stations matches by tag, so the name says nothing.
    @Test func `a genre chip keeps the directory's order`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success(Self.directoryOrder))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "Jazz"))
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }

        #expect(viewModel.query == "Jazz")
        #expect(viewModel.phase == .results(Self.directoryOrder))
    }

    @Test func `a labelled genre chip keeps the directory's order`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success(Self.directoryOrder))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "JAZZ"), label: "Jazz")
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }

        #expect(viewModel.activeGenre == Genre(name: "JAZZ"))
        #expect(viewModel.phase == .results(Self.directoryOrder))
    }

    @Test func `retrying and refiltering a genre chip keep the directory's order`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success(Self.directoryOrder))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "Jazz"))
        await waitUntil { viewModel.phase == .results(Self.directoryOrder) }
        viewModel.retry()
        await waitUntilAsync { await directory.genreStationQueries.count == 2 }
        await waitUntil { viewModel.phase != .searching }
        #expect(viewModel.phase == .results(Self.directoryOrder))

        viewModel.filters = StationSearchFilters(bitrateMin: 128)
        await waitUntilAsync { await directory.genreStationQueries.count == 3 }
        await waitUntil { viewModel.phase != .searching }
        #expect(viewModel.phase == .results(Self.directoryOrder))
    }

    /// Editing the field abandons the chip, and with it the reason to leave
    /// the order alone.
    @Test func `typing over a genre chip ranks the name search that replaces it`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success(Self.directoryOrder))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "Jazz"))
        await waitUntil { viewModel.phase == .results(Self.directoryOrder) }

        viewModel.query = "jazz"
        await waitUntilAsync { await directory.searchedQueries == ["jazz"] }
        await waitUntil { viewModel.phase != .searching }

        #expect(viewModel.activeGenre == nil)
        #expect(viewModel.phase == .results(Self.rankedForJazz))
    }

    /// The same query asked again (Try Again, a filter change) must not
    /// shuffle rows the listener has already seen.
    @Test func `running a typed query again gives the same order`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success(Self.directoryOrder))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.query = "jazz"
        await waitUntil { viewModel.phase == .results(Self.rankedForJazz) }
        viewModel.retry()
        await waitUntilAsync { await directory.searchCallCount == 2 }
        await waitUntil { viewModel.phase != .searching }
        #expect(viewModel.phase == .results(Self.rankedForJazz))

        viewModel.filters = StationSearchFilters(bitrateMin: 128)
        await waitUntilAsync { await directory.searchCallCount == 3 }
        await waitUntil { viewModel.phase != .searching }
        #expect(viewModel.phase == .results(Self.rankedForJazz))
    }

    /// The list is ranked before it is published, not published and then
    /// reordered: the directory's own order never reaches `phase`, so no row
    /// is drawn in one place and moved to another.
    @Test func `the directory's order is never published for a typed query`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success(Self.directoryOrder))
        let viewModel = SearchViewModel(directory: directory)
        let log = PhaseLog()
        log.watch(viewModel)

        viewModel.query = "jazz"
        await waitUntil { log.phases.contains(.results(Self.rankedForJazz)) }

        #expect(log.phases.contains(.results(Self.directoryOrder)) == false)
        #expect(log.phases.last == .results(Self.rankedForJazz))
    }
}

/// Every value `phase` takes, in order, for as long as the log is alive.
@MainActor
private final class PhaseLog {
    private(set) var phases: [SearchPhase] = []

    func watch(_ viewModel: SearchViewModel) {
        withObservationTracking {
            _ = viewModel.phase
        } onChange: { [weak self] in
            // `onChange` fires before the new value is stored, so it is read
            // on the next turn of the main actor, and the watch re-armed.
            Task { @MainActor in
                guard let self else { return }
                self.phases.append(viewModel.phase)
                self.watch(viewModel)
            }
        }
    }
}
