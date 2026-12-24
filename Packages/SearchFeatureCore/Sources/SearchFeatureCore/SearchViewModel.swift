import FactoryKit
import Foundation
import Observation
import RadioDirectory

public enum SearchPhase: Equatable, Sendable {
    case idle
    case searching
    case results([Station])
    case empty
    case failed(RadioDirectoryError)
}

/// Explicitly @MainActor (not just the target's default isolation): the
/// isolated deinit below requires the class itself to carry the actor
/// annotation.
@MainActor
@Observable
public final class SearchViewModel {
    private enum Configuration {
        static let resultLimit = 40
        /// Keyboard quiet required before a typed query hits the network.
        static let debounce: Duration = .milliseconds(300)
    }

    public var query: String = "" {
        didSet {
            guard query != oldValue else { return }

            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            // An edit that leaves the *trimmed* query unchanged (a trailing
            // space, an autocorrection, a paste with surrounding whitespace)
            // isn't a new search — and must not cancel the running one either.
            // Cancelling above this guard stranded `phase` on `.searching`
            // forever: the in-flight task returned on its cancellation check
            // without publishing, and nothing re-issued it because the query
            // was a duplicate. Hence the cancel lives below the guard.
            guard trimmed != lastTrimmedQuery else { return }

            // Typing over a genre chip's text turns the request back into a name
            // search. Set before `runSearch` can see it, so the very edit that
            // abandons the genre doesn't get answered as one.
            if trimmed != activeGenreQuery {
                activeGenre = nil
                activeGenreLabel = nil
            }

            searchTask?.cancel()
            // Every distinct edit restarts the window, so only the latest value
            // survives 300 ms of keyboard quiet and a superseded keystroke never
            // hits the network. Cancelling here (before the empty check) is what
            // lets clearing the field supersede a keystroke still waiting out
            // the window.
            debounceTask?.cancel()
            lastTrimmedQuery = trimmed
            guard trimmed.isEmpty == false else {
                // Clearing resets instantly; only real queries wait.
                phase = .idle
                return
            }
            debounceTask = Task { [weak self] in
                try? await Task.sleep(for: Configuration.debounce)
                guard Task.isCancelled == false, let self else { return }
                self.runSearch(trimmed)
            }
        }
    }

    public private(set) var phase: SearchPhase = .idle
    /// Seeded rather than empty, so the genre strip is on screen at first paint
    /// instead of a frame later. See ``Genre/paintTimeDefaults``.
    public private(set) var genres: [Genre] = Genre.paintTimeDefaults
    public private(set) var genreLoadError: RadioDirectoryError?
    public var filters: StationSearchFilters = .none {
        didSet {
            guard filters != oldValue else { return }
            rerunCurrentQueryForFilterChange()
        }
    }

    /// The genre chip whose stations are on screen, if the current results came
    /// from a chip rather than from typing. Drives the chip's selected state and
    /// picks the genre query over the name search below.
    public private(set) var activeGenre: Genre?

    /// What the chip for ``activeGenre`` printed, when that differs from the
    /// tag: "1980s" for the directory's "1980S". Never sent anywhere.
    @ObservationIgnored private var activeGenreLabel: String?

    /// The text the search field holds while ``activeGenre`` is on screen — its
    /// chip's label, or its name when the chip had none — trimmed, like
    /// everything that flows through `query`. The whole `Genre` is what's
    /// stored, not just this string, so the chip grid can match on identity
    /// (including `stationCount`) to decide which chip renders selected.
    private var activeGenreQuery: String? {
        guard let activeGenre else { return nil }
        return (activeGenreLabel ?? activeGenre.name).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// ``activeGenre``'s tag as the directory is asked for it. Kept apart from
    /// ``activeGenreQuery`` so tidying what a chip prints cannot change which
    /// stations it returns.
    private var activeGenreTag: String? {
        activeGenre?.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ObservationIgnored private let directory: any RadioDirectoryProviding
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var lastTrimmedQuery = ""

    public init(directory: any RadioDirectoryProviding = Container.shared.radioDirectory()) {
        self.directory = directory
    }

    isolated deinit {
        searchTask?.cancel()
        debounceTask?.cancel()
    }

    /// Replaces the seeded strip with the directory's own list.
    ///
    /// A failure leaves whatever is already on screen — the seed, or a list from
    /// an earlier call — rather than clearing to empty. Emptying it was the old
    /// behavior and it traded a usable strip for an error message: the seeded
    /// tags are real, so browsing still works, and a genre query that cannot
    /// reach the network reports that where the user asked for it. The error is
    /// still recorded for any surface that wants it.
    public func loadGenres() async {
        do {
            genres = try await directory.genres()
            genreLoadError = nil
        } catch {
            genreLoadError = error
        }
    }

    /// Browses a genre. The name lands in the search field so the results are
    /// labeled and the field's own Clear button gets you back out — but the
    /// request itself goes to the directory's genre/tag query, not to the name
    /// search. Tapping "Jazz" used to return stations *called* Jazz.
    ///
    /// - Parameter label: What the chip printed, if that is not the tag itself.
    ///   The field shows it, so the text above the results is the text that was
    ///   tapped; the directory is still asked for `genre.name`.
    public func selectGenre(_ genre: Genre, label: String? = nil) {
        activeGenre = genre
        // A blank label would empty the field and drop straight back to idle.
        let trimmedLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        activeGenreLabel = trimmedLabel?.isEmpty == false ? trimmedLabel : nil

        let trimmed = activeGenreQuery ?? ""
        guard query.trimmingCharacters(in: .whitespacesAndNewlines) != trimmed else {
            // The field already holds this text — the same chip tapped twice, or
            // a genre the user happened to type — so `query`'s `didSet` won't
            // fire. Run it here rather than leaving the chip visibly inert.
            runSearch(trimmed)
            return
        }
        // The trimmed text, not the raw one: every other value that reaches
        // `query` gets compared in trimmed form, so a directory tag arriving with
        // stray whitespace would fail `activeGenreQuery`'s check on the way in and
        // silently downgrade its own chip to a name search.
        query = trimmed
    }

    /// Re-runs whatever is currently in the field, keeping the *kind* of request
    /// intact — retrying a failed genre chip must not quietly become a name
    /// search for the genre's name.
    public func retry() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }
        runSearch(trimmed)
    }

    /// Re-runs a search that failed, for a surface coming back to the
    /// foreground, and does nothing otherwise. A search that failed offline
    /// kept its error after the connection came back, until Try Again
    /// (bauhaus-tv#11).
    public func retryAfterReturning() {
        guard case .failed = phase else { return }
        retry()
    }

    public func clearFilters() {
        filters = .none
    }

    private func runSearch(_ query: String) {
        // Cancel any pending debounced search too: immediate triggers
        // (`selectGenre`, `retry`, filter changes) supersede it, so leaving it
        // alive would flash `.searching` and issue a duplicate request 300 ms later.
        debounceTask?.cancel()
        searchTask?.cancel()
        // Only show the spinner once the debounce actually fires; setting it
        // per keystroke makes results flicker while the user is typing.
        phase = .searching
        searchTask = Task { [weak self] in
            await self?.performSearch(query)
        }
    }

    private func performSearch(_ query: String) async {
        do {
            let stations = try await fetchStations(matching: query)
            guard Task.isCancelled == false else { return }
            phase = stations.isEmpty ? .empty : .results(stations)
        } catch {
            guard Task.isCancelled == false else { return }
            phase = .failed(error)
        }
    }

    /// A chip tap asks the directory what's *tagged* with a genre; typing asks
    /// what's *named* like the query. Same phase either way — two different
    /// questions with the same shape of answer.
    ///
    /// Only the typed answer is ranked (``SearchResultRanking``). A genre's
    /// stations all match by tag, so their names say nothing about which
    /// belongs first and the directory's order is kept as it came.
    private func fetchStations(matching query: String) async throws(RadioDirectoryError) -> [Station] {
        let normalizedFilters = filters.normalized
        if let activeGenreTag, activeGenreQuery == query {
            return try await directory.stations(
                inGenre: activeGenreTag,
                limit: Configuration.resultLimit,
                filters: normalizedFilters,
            )
        }
        let stations = try await directory.searchStations(
            matching: query,
            limit: Configuration.resultLimit,
            filters: normalizedFilters,
        )
        // Ranked here, before `phase` is set, so the list is published once
        // and in its final order: no row is drawn and then moved.
        return SearchResultRanking.rank(stations, for: query)
    }

    private func rerunCurrentQueryForFilterChange() {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedQuery.isEmpty == false {
            runSearch(trimmedQuery)
            return
        }
        if let activeGenreQuery {
            runSearch(activeGenreQuery)
        }
    }
}
