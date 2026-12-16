import RadioDirectory
import SwiftUI

/// The Search tab: the system keyboard over a grid of matching stations.
///
/// Results are the same cards as the shelves on Listen, so a result plays on
/// Select and is saved to Favorites from its context menu (hold Select).
///
/// The search runs here rather than through `SearchFeatureCore`'s view model.
/// That model resolves its directory through Factory, which the tvOS target
/// bypasses on purpose (see `TVAppDependencies`), and its genre chips and
/// filters have no surface on this screen. What is left is one debounced
/// request, which `task(id:)` already expresses: a new query cancels the
/// task that was waiting on the old one.
struct TVSearchView: View {
    private enum Phase {
        case idle
        case searching
        case results([Station])
        case empty
        case failed(String)
    }

    private enum Configuration {
        static let resultLimit = 40
        /// Longer than the phone's 300 ms: each letter on the TV keyboard is a
        /// swipe and a click, so the gaps between keystrokes are wider.
        static let debounce: Duration = .milliseconds(500)
    }

    private let columns = [GridItem(.adaptive(minimum: 240), spacing: 40, alignment: .top)]

    @Environment(\.tvDirectory) private var directory
    @Environment(\.scenePhase) private var scenePhase

    @State private var query = ""
    @State private var phase: Phase = .idle
    /// Bumped to run a failed search again when the app comes back, so an
    /// offline failure doesn't stay up until the query is edited.
    @State private var retryCount = 0

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(60)
            }
            .searchable(text: $query, prompt: "Station name")
        }
        .task(id: SearchRequest(query: trimmedQuery, attempt: retryCount)) { await search(trimmedQuery) }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, case .failed = phase {
                retryCount += 1
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle:
            message("Search for a station by name. Hold Select on a result to add it to Favorites.")
        case .searching:
            ProgressView()
                .frame(maxWidth: .infinity)
        case let .results(stations):
            LazyVGrid(columns: columns, alignment: .leading, spacing: 48) {
                ForEach(stations, id: \.id) { station in
                    TVStationCard(station: station)
                }
            }
            .focusSection()
        case .empty:
            message("No stations found for “\(trimmedQuery)”.")
        case let .failed(reason):
            message(reason)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.title3)
            .foregroundStyle(.secondary)
    }

    private struct SearchRequest: Equatable {
        let query: String
        let attempt: Int
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var showsResults: Bool {
        if case .results = phase {
            return true
        }
        return false
    }

    private func search(_ text: String) async {
        guard text.isEmpty == false, let directory else {
            phase = .idle
            return
        }
        try? await Task.sleep(for: Configuration.debounce)
        guard Task.isCancelled == false else { return }

        // Results from the previous query stay up while the next one loads;
        // only a search with nothing to show yet gets the spinner.
        if showsResults == false {
            phase = .searching
        }
        do {
            let stations = try await directory.searchStations(matching: text, limit: Configuration.resultLimit)
            guard Task.isCancelled == false else { return }
            phase = stations.isEmpty ? .empty : .results(stations)
        } catch {
            guard Task.isCancelled == false else { return }
            phase = .failed(error.localizedDescription)
        }
    }
}
