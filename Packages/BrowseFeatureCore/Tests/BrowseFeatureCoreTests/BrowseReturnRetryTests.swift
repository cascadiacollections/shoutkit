@testable import BrowseFeatureCore
import Foundation
import RadioDirectory
import Testing

// bauhaus-tv#11 and shoutkit-browser-extension#290: a load that failed while
// offline kept its error on screen after the connection came back, until the
// listener found Try Again. Coming back to the app now retries what failed,
// and nothing else.
@MainActor
struct BrowseReturnRetryTests {
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 2000 where condition() == false {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func `coming back after a failed load loads again`() async {
        let directory = FakeRadioDirectory()
        await directory.setTopStationsResult(.failure(.transport("offline")))
        let viewModel = BrowseViewModel(directory: directory)
        await viewModel.refresh()
        #expect(viewModel.phase == .failed(.transport("offline")))

        await directory.setTopStationsResult(.success([.fixture(id: "a", name: "Station A")]))
        await viewModel.retryAfterReturning()

        guard case let .loaded(content) = viewModel.phase else {
            Issue.record("Expected .loaded after coming back, got \(viewModel.phase)")
            return
        }
        #expect(content.stations.map(\.id) == ["a"])
    }

    @Test func `coming back to a live list asks the directory nothing`() async {
        let directory = FakeRadioDirectory()
        await directory.setTopStationsResult(.success([.fixture(id: "a", name: "Station A")]))
        let viewModel = BrowseViewModel(directory: directory)
        await viewModel.refresh()
        let calls = await directory.topStationsCallCount

        await viewModel.retryAfterReturning()

        #expect(await directory.topStationsCallCount == calls)
    }

    @Test func `coming back after a failed refresh over a list clears the offline note`() async {
        let directory = FakeRadioDirectory()
        await directory.setTopStationsResult(.success([.fixture(id: "a", name: "Station A")]))
        let viewModel = BrowseViewModel(directory: directory)
        await viewModel.refresh()
        await directory.setTopStationsResult(.failure(.transport("offline")))
        await viewModel.refresh(source: .userInitiated)
        #expect(viewModel.refreshError == .transport("offline"))

        await directory.setTopStationsResult(.success([.fixture(id: "b", name: "Station B")]))
        await viewModel.retryAfterReturning()

        #expect(viewModel.refreshError == nil)
        guard case let .loaded(content) = viewModel.phase else {
            Issue.record("Expected .loaded, got \(viewModel.phase)")
            return
        }
        #expect(content.stations.map(\.id) == ["b"])
    }

    @Test func `coming back after a failed genre loads that genre again`() async {
        let directory = FakeRadioDirectory()
        await directory.setTopStationsResult(.success([.fixture(id: "a", name: "Station A")]))
        await directory.setGenreStations(.failure(.transport("offline")), forGenre: "Jazz")
        let viewModel = BrowseViewModel(directory: directory)
        await viewModel.refresh()
        viewModel.toggleGenreFilter("Jazz")
        await waitUntil { viewModel.genrePhase == .failed(.transport("offline")) }
        #expect(viewModel.genrePhase == .failed(.transport("offline")))

        let jazz: [Station] = [.fixture(id: "j", name: "Jazz FM")]
        await directory.setGenreStations(.success(jazz), forGenre: "Jazz")
        await viewModel.retryAfterReturning()

        #expect(viewModel.selectedGenre == "Jazz")
        #expect(viewModel.genrePhase == .loaded(jazz))
    }
}
