import RadioDirectory
@testable import SearchFeatureCore
import Testing

/// A chip prints a tidied label ("1980s") for the directory's tag ("1980S").
/// The field shows what was tapped; the directory is asked for the tag.
@MainActor
struct SearchViewModelGenreLabelTests {
    @Test func `a labelled genre shows its label and browses its tag`() async {
        let directory = FakeRadioDirectory()
        let stations: [Station] = [.fixture(id: "a", name: "Eighties FM")]
        await directory.setSearchStationsResult(.success(stations))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "1980S"), label: "1980s")
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }

        #expect(viewModel.query == "1980s")
        #expect(viewModel.activeGenre == Genre(name: "1980S"))
        #expect(viewModel.phase == .results(stations))
        let genreQueries = await directory.genreStationQueries
        let nameQueries = await directory.searchedQueries
        #expect(genreQueries == ["1980S"])
        #expect(nameQueries.isEmpty)
    }

    @Test func `retrying and refiltering a labelled genre still browse its tag`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success([.fixture(id: "a", name: "Eighties FM")]))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "1980S"), label: "1980s")
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }
        viewModel.retry()
        await waitUntilAsync { await directory.genreStationQueries.count == 2 }
        viewModel.filters = StationSearchFilters(bitrateMin: 128)
        await waitUntilAsync { await directory.genreStationQueries.count == 3 }

        let genreQueries = await directory.genreStationQueries
        let nameQueries = await directory.searchedQueries
        #expect(genreQueries == ["1980S", "1980S", "1980S"])
        #expect(nameQueries.isEmpty)
    }

    @Test func `tapping a labelled chip twice repeats the genre query`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success([.fixture(id: "a", name: "Eighties FM")]))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "1980S"), label: "1980s")
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }
        viewModel.selectGenre(Genre(name: "1980S"), label: "1980s")
        await waitUntilAsync { await directory.genreStationQueries.count == 2 }

        let genreQueries = await directory.genreStationQueries
        #expect(genreQueries == ["1980S", "1980S"])
    }

    /// Typing the label by hand is a name search, as typing a genre's name
    /// always was. Only a chip tap browses a tag.
    @Test func `typing over a labelled genre returns to name search`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success([.fixture(id: "a", name: "Eighties FM")]))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "1980S"), label: "1980s")
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }
        viewModel.query = "1980s hits"
        await waitUntilAsync { await directory.searchedQueries.isEmpty == false }

        #expect(viewModel.activeGenre == nil)
        let nameQueries = await directory.searchedQueries
        #expect(nameQueries == ["1980s hits"])
    }

    @Test func `a blank label falls back to the genre's name`() {
        let viewModel = SearchViewModel(directory: FakeRadioDirectory())

        viewModel.selectGenre(Genre(name: "Jazz"), label: "  ")

        #expect(viewModel.query == "Jazz")
        #expect(viewModel.activeGenre == Genre(name: "Jazz"))
    }

    @Test func `a label left over from one chip does not rename the next`() async {
        let directory = FakeRadioDirectory()
        await directory.setSearchStationsResult(.success([.fixture(id: "a", name: "Blue Note Radio")]))
        let viewModel = SearchViewModel(directory: directory)

        viewModel.selectGenre(Genre(name: "1980S"), label: "1980s")
        viewModel.selectGenre(Genre(name: "Jazz"))
        await waitUntil { viewModel.phase != .idle && viewModel.phase != .searching }

        #expect(viewModel.query == "Jazz")
        let genreQueries = await directory.genreStationQueries
        #expect(genreQueries == ["Jazz"])
    }
}
