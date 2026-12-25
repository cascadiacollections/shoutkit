import Foundation
import OSLog

/// Reports that a station was actually played, so a community directory can count
/// popularity. Fire-and-forget: failures must never affect playback.
public protocol StationPlayReporting: Sendable {
    func reportPlay(stationID: Station.ID) async
}

/// Directory client for Radio-Browser (radio-browser.info) — a free, open-source,
/// keyless community radio directory. Unlike SHOUTcast, responses are JSON and
/// station objects carry a directly playable `url_resolved`, so no PLS/M3U
/// resolution step is needed.
///
/// The service is DNS-load-balanced across community mirrors with no single fixed
/// endpoint; requests walk `hosts` in order so a dead mirror doesn't take
/// discovery down. Etiquette per the API docs: send a descriptive User-Agent, and
/// report plays via `/json/url/{stationuuid}` (see ``reportPlay(stationID:)``).
public actor RadioBrowserDirectoryClient: RadioDirectoryProviding, StationPlayReporting {
    /// `all.api.radio-browser.info` round-robins across healthy mirrors at the DNS
    /// level; the named mirrors are direct fallbacks if it misbehaves.
    public static let defaultHosts: [URL] = [
        URL(string: "https://all.api.radio-browser.info") ?? URL(fileURLWithPath: "/"),
        URL(string: "https://de1.api.radio-browser.info") ?? URL(fileURLWithPath: "/"),
    ]

    /// Sent as the `User-Agent` on every request when a caller supplies nothing
    /// else. Radio-Browser rate-limits by agent, so identify your own app rather
    /// than sharing this one's budget.
    public static let defaultUserAgent = "ShoutKit/0.1"

    private let hosts: [URL]
    private let transport: any HTTPTransporting
    private let retryPolicy: RetryPolicy
    private let geoFilterProvider: any RadioBrowserGeoFilterProviding?
    private let userAgent: String
    private let logger = Logger(subsystem: "ShoutKit.RadioDirectory", category: "RadioBrowserDirectoryClient")

    /// - Parameters:
    ///   - hosts: Mirrors to walk in order. An empty array falls back to
    ///     ``defaultHosts``.
    ///   - transport: The HTTP transport to issue requests through.
    ///   - retryPolicy: Timeout and backoff for mirror failover.
    ///   - geoFilterProvider: Supplies the region ``topStations(limit:)`` puts
    ///     first, or `nil` for the global list only. Search and genre results
    ///     are never region-filtered.
    ///   - userAgent: Value sent as `User-Agent`. Radio-Browser is volunteer-run
    ///     and rate-limits by agent; pass your own app's identifier.
    public init(
        hosts: [URL] = RadioBrowserDirectoryClient.defaultHosts,
        transport: any HTTPTransporting = URLSessionHTTPTransport.shared,
        retryPolicy: RetryPolicy = .interactive,
        geoFilterProvider: any RadioBrowserGeoFilterProviding? = nil,
        userAgent: String = RadioBrowserDirectoryClient.defaultUserAgent,
    ) {
        self.hosts = hosts.isEmpty ? RadioBrowserDirectoryClient.defaultHosts : hosts
        self.transport = transport
        self.retryPolicy = retryPolicy
        self.geoFilterProvider = geoFilterProvider
        self.userAgent = userAgent.isEmpty ? RadioBrowserDirectoryClient.defaultUserAgent : userAgent
    }

    // MARK: - RadioDirectoryProviding

    public func genres() async throws(RadioDirectoryError) -> [Genre] {
        let data = try await request(
            path: "/json/tags",
            queryItems: [
                URLQueryItem(name: "order", value: "stationcount"),
                URLQueryItem(name: "reverse", value: "true"),
                URLQueryItem(name: "hidebroken", value: "true"),
                URLQueryItem(name: "limit", value: "48"),
            ],
        )

        let tags = try decodeList(RadioBrowserTag.self, from: data)
        // `rock` and `Rock ` are separate tags that read the same once
        // capitalized, and a genre's name is its identity in the strip: keep
        // the first, which has the most stations.
        return tags.compactMap { tag in
            let name = tag.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard name.isEmpty == false else { return nil }
            return Genre(name: name.capitalized, stationCount: tag.stationcount)
        }
        .uniqued(on: \.name)
    }

    /// The most-played stations, with the geo filter's region first.
    ///
    /// The global list comes from `topclick`, which ignores `countrycode`
    /// (verified 2026-11-14: FR, JP and no filter return the same list). The
    /// regional list is the same ranking — click count, descending — from the
    /// search endpoint, which does honour it. Regional stations come first and
    /// the global list fills whatever is left, so a region with few stations
    /// never leaves Listen Now thin. A failed regional request degrades to the
    /// global list; only a failed global request is an error.
    public func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station] {
        let limit = max(limit, 1)
        let countryCode = await geoFilterProvider?.currentGeoFilter()?.countryCode
        async let regional = regionalTopStations(countryCode: countryCode, limit: limit)

        let global = try await requestStations(
            path: "/json/stations/topclick",
            queryItems: [
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "hidebroken", value: "true"),
            ],
        )
        return await Self.regionalFirst(regional, then: global, limit: limit)
    }

    private func regionalTopStations(countryCode: String?, limit: Int) async -> [Station] {
        guard let countryCode else { return [] }
        return (try? await requestStations(
            path: "/json/stations/search",
            queryItems: [
                URLQueryItem(name: "countrycode", value: countryCode),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "hidebroken", value: "true"),
                URLQueryItem(name: "order", value: "clickcount"),
                URLQueryItem(name: "reverse", value: "true"),
            ],
        )) ?? []
    }

    /// `regional` in order, then `global` without repeats, capped at `limit`.
    static func regionalFirst(_ regional: [Station], then global: [Station], limit: Int) -> [Station] {
        var seen = Set<Station.ID>()
        var merged: [Station] = []
        for station in regional + global where merged.count < limit && seen.insert(station.id).inserted {
            merged.append(station)
        }
        return merged
    }

    public func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await searchStations(matching: query, limit: limit, filters: .none)
    }

    public func searchStations(
        matching query: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedQuery.isEmpty == false else {
            return []
        }
        let normalizedFilters = filters.normalized

        let stations = try await requestStations(
            path: "/json/stations/search",
            queryItems: [
                URLQueryItem(name: "name", value: trimmedQuery),
                URLQueryItem(name: "limit", value: String(max(limit, 1))),
                URLQueryItem(name: "hidebroken", value: "true"),
                URLQueryItem(name: "order", value: "clickcount"),
                URLQueryItem(name: "reverse", value: "true"),
            ] + normalizedFilters.radioBrowserQueryItems(),
        )
        // The same floor the request was sent with. `prefix` traps on a
        // negative count.
        return Array(normalizedFilters.serverFiltered.apply(to: stations).prefix(max(limit, 1)))
    }

    public func stations(inGenre genre: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await stations(inGenre: genre, limit: limit, filters: .none)
    }

    public func stations(
        inGenre genre: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        let trimmedGenre = genre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedGenre.isEmpty == false else {
            return []
        }
        let normalizedFilters = filters.normalized

        // Radio-Browser tags are stored lowercase; `genres()` capitalizes for display.
        let tagList = [trimmedGenre, normalizedFilters.tag]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { $0.isEmpty == false }
            .joined(separator: ",")

        let stations = try await requestStations(
            path: "/json/stations/search",
            queryItems: [
                URLQueryItem(name: "tagList", value: tagList),
                URLQueryItem(name: "limit", value: String(max(limit, 1))),
                URLQueryItem(name: "hidebroken", value: "true"),
                URLQueryItem(name: "order", value: "clickcount"),
                URLQueryItem(name: "reverse", value: "true"),
            ] + normalizedFilters.radioBrowserQueryItems(excludingTag: true),
        )
        // The same floor the request was sent with. `prefix` traps on a
        // negative count.
        return Array(normalizedFilters.serverFiltered.apply(to: stations).prefix(max(limit, 1)))
    }

    public func station(id: Station.ID) async throws(RadioDirectoryError) -> Station? {
        guard id.rawValue.isEmpty == false else { return nil }
        let data = try await request(
            path: "/json/stations/byuuid",
            queryItems: [URLQueryItem(name: "uuids", value: id.rawValue)],
        )
        let stations = try decodeList(RadioBrowserStation.self, from: data)
        return stations.compactMap(Self.station(from:)).first
    }

    public func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint {
        if let preferredStreamURL = station.preferredStreamURL {
            return StreamEndpoint(
                stationID: station.id,
                url: preferredStreamURL,
                format: StreamFormat(url: preferredStreamURL),
            )
        }

        // A station that lost its snapshot URL (e.g. an old persisted record) can
        // still be re-resolved by UUID.
        let data = try await request(
            path: "/json/stations/byuuid",
            queryItems: [URLQueryItem(name: "uuids", value: station.id.rawValue)],
        )

        let stations = try decodeList(RadioBrowserStation.self, from: data)
        guard let resolved = stations.compactMap(Self.station(from:)).first,
              let streamURL = resolved.preferredStreamURL
        else {
            throw RadioDirectoryError.emptyPlaylist
        }

        return StreamEndpoint(
            stationID: station.id,
            url: streamURL,
            format: StreamFormat(url: streamURL),
        )
    }

    // MARK: - StationPlayReporting

    /// Radio-Browser etiquette: `GET /json/url/{stationuuid}` when a station is
    /// actually played, so the community directory can rank popularity. Only
    /// stations sourced from Radio-Browser have UUID identifiers — bundled or
    /// SHOUTcast stations are skipped rather than sending garbage requests.
    public func reportPlay(stationID: Station.ID) async {
        guard UUID(uuidString: stationID.rawValue) != nil else { return }
        _ = try? await request(path: "/json/url/\(stationID.rawValue)", queryItems: [])
    }

    // MARK: - Transport

    /// A JSON array of `Element`, keeping the records that decode. See
    /// ``RadioBrowserList``.
    private func decodeList<Element: Decodable>(
        _: Element.Type,
        from data: Data,
    ) throws(RadioDirectoryError) -> [Element] {
        do {
            return try JSONDecoder().decode(RadioBrowserList<Element>.self, from: data).elements
        } catch {
            throw RadioDirectoryError.parsingFailed(
                String(localized: "The Radio-Browser response could not be parsed.", bundle: .module),
            )
        }
    }

    private func requestStations(
        path: String,
        queryItems: [URLQueryItem],
    ) async throws(RadioDirectoryError) -> [Station] {
        let data = try await request(path: path, queryItems: queryItems)
        return try decodeList(RadioBrowserStation.self, from: data).compactMap(Self.station(from:))
    }

    /// Walks the mirror list in order with backoff, bounded by the retry policy:
    /// with `maximumRetries == 0` it makes a single attempt so a transport error
    /// surfaces to the caller instead of being masked by silently walking to the
    /// next mirror.
    private func request(path: String, queryItems: [URLQueryItem]) async throws(RadioDirectoryError) -> Data {
        let transport = self.transport
        let retryPolicy = self.retryPolicy
        let logger = self.logger
        let hosts = self.hosts
        let userAgent = self.userAgent
        let attemptBudget = min(hosts.count, retryPolicy.maximumRetries + 1)

        do {
            return try await transport.retryingData(
                retryPolicy: retryPolicy,
                totalAttempts: attemptBudget,
                maximumBodyBytes: Self.maximumBodyBytes,
                validate: { data in try Self.validateBody(data) },
                onRetry: { _, delay in
                    logger.debug(
                        "Radio-Browser request failed; trying next mirror in \(delay, privacy: .public) seconds",
                    )
                },
                request: { attempt in
                    var request = try URLRequest(
                        url: url(host: hosts[attempt], path: path, queryItems: queryItems),
                        timeoutInterval: retryPolicy.timeout,
                    )
                    // Radio-Browser asks clients to identify themselves with a speaking agent.
                    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                    return request
                },
            )
        } catch {
            throw Self.directoryError(from: error)
        }
    }

    // `nonisolated`: pure URL assembly touching no actor state, so the shared
    // transport's synchronous `request` builder can call it off the actor.
    private nonisolated func url(
        host: URL,
        path: String,
        queryItems: [URLQueryItem],
    ) throws(RadioDirectoryError) -> URL {
        var components = URLComponents(url: host, resolvingAgainstBaseURL: false)
        components?.path = path
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        components?.escapePlusInQueryValues()

        guard let url = components?.url else {
            throw RadioDirectoryError.invalidURL
        }

        return url
    }

    private static func directoryError(from error: Error) -> RadioDirectoryError {
        if let radioDirectoryError = error as? RadioDirectoryError {
            return radioDirectoryError
        }

        if let transportError = error as? HTTPTransportError {
            switch transportError {
            case let .transport(message):
                return .transport(message)
            case .invalidResponse:
                return .invalidResponse
            case let .httpStatus(statusCode):
                return .httpStatus(statusCode)
            }
        }

        return .transport(error.localizedDescription)
    }
}
