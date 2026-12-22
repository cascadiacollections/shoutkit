import RadioDirectory
@testable import SearchFeatureCore
import Testing

/// Split from `SearchViewModelTests` to stay within SwiftLint's
/// `type_body_length` limit.
@MainActor
struct SearchViewModelDebounceTests {
    @Test func `changing filters inside the debounce window cancels the pending search`() async {
        let directory = FakeRadioDirectory()
        let stations: [Station] = [.fixture(id: "a", name: "Station A")]
        await directory.setSearchStationsResult(.success(stations))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.query = "jazz"
        viewModel.filters = StationSearchFilters(bitrateMin: 128)
        await waitUntil { viewModel.phase == .results(stations) }
        // Past the 300 ms debounce window: an uncancelled debounce task would
        // fire a second identical search and flash `.searching`.
        try? await Task.sleep(for: .milliseconds(400))

        let callCount = await directory.searchCallCount
        #expect(callCount == 1)
    }

    @Test func `selecting a matching genre chip inside the debounce window cancels the pending search`() async {
        let directory = FakeRadioDirectory()
        let stations: [Station] = [.fixture(id: "a", name: "Blue Note Radio", genre: "Jazz")]
        await directory.setSearchStationsResult(.success(stations))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.query = "Jazz"
        viewModel.selectGenre(Genre(name: "Jazz"))
        await waitUntil { viewModel.phase == .results(stations) }
        try? await Task.sleep(for: .milliseconds(400))

        let genreQueries = await directory.genreStationQueries
        let nameQueries = await directory.searchedQueries
        #expect(genreQueries == ["Jazz"])
        #expect(nameQueries.isEmpty)
    }
}
