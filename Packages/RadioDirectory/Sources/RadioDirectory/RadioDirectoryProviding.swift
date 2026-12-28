import Foundation

public protocol RadioDirectoryProviding: Sendable {
    func genres() async throws(RadioDirectoryError) -> [Genre]
    func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station]
    func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station]
    func searchStations(
        matching query: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station]
    /// Stations belonging to a genre/tag, ordered by popularity where the
    /// directory supports it. Distinct from `searchStations`, which matches names.
    func stations(inGenre genre: String, limit: Int) async throws(RadioDirectoryError) -> [Station]
    func stations(
        inGenre genre: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station]
    /// Looks up a station by identifier for consumers (like App Intents) that
    /// need to rehydrate a previously saved entity id.
    func station(id: Station.ID) async throws(RadioDirectoryError) -> Station?
    func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint
}

/// How many stations the filtering defaults below ask the directory for.
///
/// They filter client-side, so asking for exactly `limit` returns a short or
/// empty list whenever the first `limit` matches fail the filters, even though
/// the directory has more that pass. Asking for four times as many, capped,
/// covers that without turning one search into an unbounded fetch.
private func filteredFetchLimit(_ limit: Int, filters: StationSearchFilters) -> Int {
    guard filters.isActive, limit > 0 else { return limit }
    return max(limit, min(limit.multipliedReportingOverflow(by: 4).partialValue, 500))
}

public extension RadioDirectoryProviding {
    func searchStations(
        matching query: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        let filters = filters.normalized
        let stations = try await searchStations(matching: query, limit: filteredFetchLimit(limit, filters: filters))
        return Array(filters.apply(to: stations).prefix(limit))
    }

    /// Fallback for directories without a dedicated genre query: a plain search,
    /// which for the simple directories here also matches the genre field.
    func stations(inGenre genre: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await searchStations(matching: genre, limit: limit)
    }

    func stations(
        inGenre genre: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        let filters = filters.normalized
        let stations = try await stations(inGenre: genre, limit: filteredFetchLimit(limit, filters: filters))
        return Array(filters.apply(to: stations).prefix(limit))
    }

    /// - Warning: This default always returns `nil`. It exists so a directory
    ///   with no lookup-by-id endpoint still conforms, but the effect is silent:
    ///   a station saved by an App Intent or a Home Screen widget will
    ///   fail to rehydrate against this directory, with no compiler warning
    ///   and no thrown error to signal it — `nil` is also the correct answer
    ///   for "not found." An implementation backed by a real directory should
    ///   override this rather than inherit it.
    func station(id _: Station.ID) async throws(RadioDirectoryError) -> Station? {
        nil
    }
}

/// ShoutKit's own editorial curation (KEXP), not part of the directory
/// abstraction — an adopter implementing ``RadioDirectoryProviding`` for a
/// different service has no reason to reference this type. It lives in this
/// package, rather than an app target, because it is the one module all
/// three app targets (iOS, watchOS, tvOS) and the shortcut provider already
/// share; `Persistence` and `Playback` are the only other candidates and fit
/// this data less than `RadioDirectory` does. See ``PreferredRadioDirectory``
/// and ``BundledRadioDirectory``, which take stations as a parameter rather
/// than defaulting to this so the curation stays visible at each call site.
public enum PreferredStations {
    public static let all: [Station] = [
        kexpHighBandwidth,
        kexpLowBandwidth,
    ]

    public static let kexpHighBandwidth = Station(
        id: "preferred-kexp-160-aac",
        name: "KEXP 90.3 FM",
        genre: "Eclectic / Indie",
        listenerCount: 0,
        bitrate: 160,
        artworkURL: URL(string: "https://www.kexp.org/static/assets/img/icons/apple-touch-icon.png"),
        preferredStreamURL: URL(string: "https://kexp.streamguys1.com/kexp160.aac"),
    )

    public static let kexpLowBandwidth = Station(
        id: "preferred-kexp-64-aac",
        name: "KEXP 64K AAC",
        genre: "Eclectic / Indie",
        listenerCount: 0,
        bitrate: 64,
        artworkURL: URL(string: "https://www.kexp.org/static/assets/img/icons/apple-touch-icon.png"),
        preferredStreamURL: URL(string: "https://kexp.streamguys1.com/kexp64.aac"),
    )
}

public struct PreferredRadioDirectory: RadioDirectoryProviding {
    private let base: any RadioDirectoryProviding
    private let preferredStations: [Station]

    /// - Parameters:
    ///   - base: The directory to decorate.
    ///   - preferredStations: Stations pinned ahead of `base`'s results. No
    ///     default: ``PreferredStations`` is ShoutKit's own editorial choice, and
    ///     inheriting it silently is not something a library should do to an
    ///     adopter. Pass `PreferredStations.all` to opt into it.
    public init(
        base: any RadioDirectoryProviding,
        preferredStations: [Station],
    ) {
        self.base = base
        self.preferredStations = preferredStations
    }

    public func genres() async throws(RadioDirectoryError) -> [Genre] {
        let genres = try await base.genres()
        let preferredGenres = preferredStations.map { Genre(name: $0.genre) }
        return (preferredGenres + genres).uniqued { $0.name.lowercased() }
    }

    public func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        let remainingLimit = max(limit - preferredStations.count, 0)
        let stations = try await base.topStations(limit: remainingLimit)
        return Array((preferredStations + stations).uniqued { $0.name.lowercased() }.prefix(limit))
    }

    public func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await searchStations(matching: query, limit: limit, filters: .none)
    }

    public func searchStations(
        matching query: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedQuery.isEmpty == false else {
            return []
        }

        let preferredMatches = preferredStations.filter { station in
            station.name.localizedStandardContains(trimmedQuery)
                || station.genre.localizedStandardContains(trimmedQuery)
        }
        .filter(filters.normalized.matches)

        let baseLimit = max(limit - preferredMatches.count, 0)
        let stations = try await base.searchStations(matching: query, limit: baseLimit, filters: filters)
        return Array((preferredMatches + stations).uniqued { $0.name.lowercased() }.prefix(limit))
    }

    public func stations(inGenre genre: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await stations(inGenre: genre, limit: limit, filters: .none)
    }

    public func stations(
        inGenre genre: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        // Forward to the base's real genre query (the protocol default would
        // degrade this into a name search), layering matching preferred stations
        // on top as everywhere else.
        let preferredMatches = preferredStations.filter { station in
            station.genre.localizedCaseInsensitiveContains(genre)
        }
        .filter(filters.normalized.matches)

        let baseLimit = max(limit - preferredMatches.count, 0)
        let stations = try await base.stations(inGenre: genre, limit: baseLimit, filters: filters)
        return Array((preferredMatches + stations).uniqued { $0.name.lowercased() }.prefix(limit))
    }

    public func station(id: Station.ID) async throws(RadioDirectoryError) -> Station? {
        if let preferredStation = preferredStations.first(where: { $0.id == id }) {
            return preferredStation
        }
        return try await base.station(id: id)
    }

    public func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint {
        if let preferredStreamURL = station.preferredStreamURL {
            return StreamEndpoint(
                stationID: station.id,
                url: preferredStreamURL,
                format: StreamFormat(url: preferredStreamURL),
            )
        }

        return try await base.streamEndpoint(for: station)
    }
}

public struct BundledRadioDirectory: RadioDirectoryProviding {
    private let stations: [Station]

    /// - Parameter stations: The fixed station list to serve. No default, for
    ///   the same reason as ``PreferredRadioDirectory``: the curated set is this
    ///   app's, not every adopter's.
    public init(stations: [Station]) {
        self.stations = stations
    }

    public func genres() async throws(RadioDirectoryError) -> [Genre] {
        stations.map { Genre(name: $0.genre) }.uniqued { $0.name.lowercased() }
    }

    public func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        return Array(stations.prefix(limit))
    }

    public func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedQuery.isEmpty == false else {
            return []
        }

        let matches = stations.filter { station in
            station.name.localizedStandardContains(trimmedQuery)
                || station.genre.localizedStandardContains(trimmedQuery)
        }

        return Array(matches.prefix(limit))
    }

    public func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint {
        guard let streamURL = station.preferredStreamURL else {
            throw RadioDirectoryError.emptyPlaylist
        }

        return StreamEndpoint(
            stationID: station.id,
            url: streamURL,
            format: StreamFormat(url: streamURL),
        )
    }

    public func station(id: Station.ID) async throws(RadioDirectoryError) -> Station? {
        stations.first(where: { $0.id == id })
    }
}

public struct PreviewRadioDirectory: RadioDirectoryProviding {
    public init() {}

    public func genres() async throws(RadioDirectoryError) -> [Genre] {
        [
            Genre(name: "Electronic", stationCount: 128),
            Genre(name: "Jazz", stationCount: 84),
            Genre(name: "Public Radio", stationCount: 51),
        ]
    }

    public func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        return Array(Self.sampleStations.prefix(limit))
    }

    public func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0, query.isEmpty == false else {
            return []
        }

        return Array(Self.sampleStations.filter { station in
            station.name.localizedStandardContains(query) || station.genre.localizedStandardContains(query)
        }.prefix(limit))
    }

    public func station(id: Station.ID) async throws(RadioDirectoryError) -> Station? {
        Self.sampleStations.first(where: { $0.id == id })
    }

    public func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint {
        let fallbackURL = URL(string: "https://example.com/\(station.id.rawValue).m3u8")

        return StreamEndpoint(
            stationID: station.id,
            url: fallbackURL ?? URL(fileURLWithPath: "/dev/null"),
            format: .hls,
        )
    }

    public static let sampleStations: [Station] = [
        PreferredStations.kexpHighBandwidth,
        PreferredStations.kexpLowBandwidth,
        Station(id: "ambient-current", name: "Ambient Current", genre: "Electronic", listenerCount: 1842, bitrate: 128),
        Station(id: "midnight-jazz", name: "Midnight Jazz", genre: "Jazz", listenerCount: 1320, bitrate: 192),
        Station(id: "city-signal", name: "City Signal", genre: "Public Radio", listenerCount: 966, bitrate: 128),
        Station(id: "deep-orbit", name: "Deep Orbit", genre: "Electronic", listenerCount: 724, bitrate: 256),
    ]
}
