import Foundation
import OSLog

public actor ShoutcastDirectoryClient: RadioDirectoryProviding {
    private let apiKey: String
    private let endpoints: ShoutcastEndpoints
    private let transport: any HTTPTransporting
    private let retryPolicy: RetryPolicy
    private let userAgent: String
    private let logger = Logger(subsystem: "ShoutKit.RadioDirectory", category: "ShoutcastDirectoryClient")

    /// - Parameters:
    ///   - apiKey: SHOUTcast developer key.
    ///   - endpoints: Base URLs to query.
    ///   - transport: The HTTP transport to issue requests through.
    ///   - retryPolicy: Timeout and backoff for failed requests.
    ///   - userAgent: Value sent as `User-Agent`. Pass your own app's identifier
    ///     rather than shipping under ShoutKit's.
    public init(
        apiKey: String,
        endpoints: ShoutcastEndpoints = .production,
        transport: any HTTPTransporting = URLSessionHTTPTransport.shared,
        retryPolicy: RetryPolicy = .default,
        userAgent: String = RadioBrowserDirectoryClient.defaultUserAgent,
    ) {
        self.apiKey = apiKey
        self.endpoints = endpoints
        self.transport = transport
        self.retryPolicy = retryPolicy
        self.userAgent = userAgent.isEmpty ? RadioBrowserDirectoryClient.defaultUserAgent : userAgent
    }

    public func genres() async throws(RadioDirectoryError) -> [Genre] {
        let data = try await request(endpoint: "genrelist", queryItems: [])
        return try ShoutcastXMLParser.parseGenres(from: data)
    }

    public func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        let data = try await request(endpoint: "Top500", queryItems: [])
        return try Array(ShoutcastXMLParser.parseStations(from: data).prefix(limit))
    }

    public func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0, query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return []
        }

        let data = try await request(
            endpoint: "stationsearch",
            queryItems: [
                URLQueryItem(name: "search", value: query),
            ],
        )

        return try Array(ShoutcastXMLParser.parseStations(from: data).prefix(limit))
    }

    public func stations(inGenre genre: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0, genre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return []
        }

        let data = try await request(
            endpoint: "genresearch",
            queryItems: [
                URLQueryItem(name: "genre", value: genre),
            ],
        )

        return try Array(ShoutcastXMLParser.parseStations(from: data).prefix(limit))
    }

    public func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint {
        let data = try await request(url: endpoints.tuneInURL(stationID: station.id), requiresAPIKey: false)
        // Playlists are short ASCII/UTF-8 text; decode totally (lossy on stray
        // bytes) rather than failably — PlaylistParser rejects anything without a
        // valid stream URL regardless.
        // swiftlint:disable:next optional_data_string_conversion
        let playlist = String(decoding: data, as: UTF8.self)
        let streamURL = try PlaylistParser.firstStreamURL(
            in: playlist,
            playlistURL: endpoints.tuneInURL(stationID: station.id),
        )

        return StreamEndpoint(
            stationID: station.id,
            url: streamURL,
            format: StreamFormat(url: streamURL),
        )
    }

    private func request(endpoint: String, queryItems: [URLQueryItem]) async throws(RadioDirectoryError) -> Data {
        let url = try endpoints.legacyURL(endpoint: endpoint, apiKey: apiKey, queryItems: queryItems)
        return try await request(url: url, requiresAPIKey: true)
    }

    private func request(url: URL, requiresAPIKey: Bool) async throws(RadioDirectoryError) -> Data {
        if requiresAPIKey, apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw RadioDirectoryError.missingAPIKey
        }

        let transport = self.transport
        let retryPolicy = self.retryPolicy
        let logger = self.logger
        let userAgent = self.userAgent

        do {
            return try await transport.retryingData(
                retryPolicy: retryPolicy,
                totalAttempts: retryPolicy.maximumRetries + 1,
                shouldRetry: { error in
                    Self.isWorthRetrying(Self.directoryError(from: error))
                },
                onRetry: { _, delay in
                    logger.debug("Directory request failed; retrying in \(delay, privacy: .public) seconds")
                },
                request: { _ in
                    var request = URLRequest(url: url, timeoutInterval: retryPolicy.timeout)
                    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                    return request
                },
            )
        } catch {
            throw Self.directoryError(from: error)
        }
    }

    /// Retrying a permanent failure (a 401 or 403 from a bad API key, say) just
    /// delays the error by the whole backoff window. `isRetryable` is true for
    /// every HTTP status, because it answers whether the UI should offer "try
    /// again", so the 4xx cut is made here: only 408 and 429 are worth another
    /// automatic attempt.
    static func isWorthRetrying(_ error: RadioDirectoryError) -> Bool {
        if case let .httpStatus(statusCode) = error, (400 ..< 500).contains(statusCode) {
            return statusCode == 408 || statusCode == 429
        }
        return error.isRetryable
    }

    private static func directoryError(from error: Error) -> RadioDirectoryError {
        RadioDirectoryError(wrapping: error)
    }
}

public struct ShoutcastEndpoints: Sendable {
    public let legacyBaseURL: URL
    public let tuneInBaseURL: URL

    public init(legacyBaseURL: URL, tuneInBaseURL: URL) {
        self.legacyBaseURL = legacyBaseURL
        self.tuneInBaseURL = tuneInBaseURL
    }

    public static let production = ShoutcastEndpoints(
        legacyBaseURL: URL(string: "https://api.shoutcast.com/legacy") ?? URL(fileURLWithPath: "/"),
        tuneInBaseURL: URL(string: "https://yp.shoutcast.com/sbin/tunein-station.pls") ?? URL(fileURLWithPath: "/"),
    )

    public func legacyURL(
        endpoint: String,
        apiKey: String,
        queryItems: [URLQueryItem],
    ) throws(RadioDirectoryError) -> URL {
        let endpointURL = legacyBaseURL.appendingPathComponent(endpoint)
        var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "k", value: apiKey)] + queryItems
        components?.escapePlusInQueryValues()

        guard let url = components?.url else {
            throw RadioDirectoryError.invalidURL
        }

        return url
    }

    public func tuneInURL(stationID: Station.ID) -> URL {
        var components = URLComponents(url: tuneInBaseURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "id", value: stationID.rawValue),
        ]

        return components?.url ?? tuneInBaseURL
    }
}

public struct RetryPolicy: Sendable {
    public let maximumRetries: Int
    public let timeout: TimeInterval
    public let baseDelay: TimeInterval

    public init(maximumRetries: Int, timeout: TimeInterval, baseDelay: TimeInterval) {
        self.maximumRetries = maximumRetries
        self.timeout = timeout
        self.baseDelay = baseDelay
    }

    public static let `default` = RetryPolicy(maximumRetries: 2, timeout: 12, baseDelay: 0.35)

    /// For user-facing directory discovery (top stations, genres, search) where a
    /// dead first mirror should fail over fast rather than stalling the screen.
    /// The 5s timeout means a single unhealthy host costs ~5s (plus backoff)
    /// before the next mirror is tried, not the 12s the batch/`default` policy
    /// tolerates for background work.
    public static let interactive = RetryPolicy(maximumRetries: 2, timeout: 5, baseDelay: 0.35)

    public func delay(forAttempt attempt: Int) -> TimeInterval {
        baseDelay * pow(2, Double(attempt))
    }
}

/// The first stream a playlist body names, for the two places that keep one
/// URL: a SHOUTcast tune-in and a station added by URL. The rules are
/// ``StreamPlaylists``'; playback follows every entry (``PlaylistResolver``).
enum PlaylistParser {
    /// The first playable entry of `playlist`, read in any of the four
    /// formats. Relative entries resolve against `playlistURL`, and are
    /// refused without one. An HLS body names `playlistURL` itself.
    static func firstStreamURL(
        in playlist: String,
        playlistURL: URL? = nil,
    ) throws(RadioDirectoryError) -> URL {
        let entries = StreamPlaylists.entries(in: playlist, base: playlistURL)
        if entries.isHLS, let playlistURL {
            return playlistURL
        }
        guard let first = entries.urls.first else {
            throw RadioDirectoryError.emptyPlaylist
        }
        return first
    }
}

enum ShoutcastXMLParser {
    /// A genre's name is its identity in the genre strip, as a station's ID
    /// is in a list, so each is kept once, the first time it appears: two
    /// rows with one identity confuse SwiftUI's `ForEach`.
    static func parseGenres(from data: Data) throws(RadioDirectoryError) -> [Genre] {
        let delegate = GenreParserDelegate()
        try parse(data: data, delegate: delegate)
        return delegate.genres.uniqued(on: \.name)
    }

    static func parseStations(from data: Data) throws(RadioDirectoryError) -> [Station] {
        let delegate = StationParserDelegate()
        try parse(data: data, delegate: delegate)
        return delegate.stations.uniqued(on: \.id)
    }

    /// A count attribute as a number of at least zero, or `nil`.
    static func count(_ text: String?) -> Int? {
        text.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.flatMap { $0 >= 0 ? $0 : nil }
    }

    /// A station's genre as it is captioned.
    ///
    /// SHOUTcast gives each station one genre, in the broadcaster's own
    /// capitals, so it is not capitalized again. Otherwise it gets what a
    /// Radio-Browser tag gets (``StationGenre``): "Misc" and "Various" are
    /// not genres, and a station with none is "Radio" in either directory.
    static func genre(_ text: String?) -> String {
        guard let genre = trimmed(text), StationGenre.isGenre(genre) else {
            return StationGenre.fallback
        }
        return StationGenre.label(for: genre)
    }

    /// An attribute's text without surrounding white space, or `nil` when
    /// that leaves nothing.
    static func trimmed(_ text: String?) -> String? {
        let value = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    private static func parse(data: Data, delegate: XMLParserDelegate) throws(RadioDirectoryError) {
        let parser = XMLParser(data: data)
        parser.delegate = delegate

        guard parser.parse() else {
            let message = parser.parserError?.localizedDescription
                ?? String(localized: "The SHOUTcast XML response could not be parsed.", bundle: .module)
            throw RadioDirectoryError.parsingFailed(message)
        }
    }
}

private final class GenreParserDelegate: NSObject, XMLParserDelegate {
    private(set) var genres: [Genre] = []

    func parser(
        _: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes attributeDict: [String: String] = [:],
    ) {
        // Locale-independent: XML element names are protocol tokens, and
        // localized folding fails on i/I under e.g. the Turkish locale.
        guard elementName.caseInsensitiveCompare("genre") == .orderedSame else {
            return
        }

        let name = ShoutcastXMLParser.trimmed(attributeDict["name"] ?? attributeDict["Name"])
        let count = attributeDict["count"] ?? attributeDict["stationcount"] ?? attributeDict["stationCount"]

        guard let name else {
            return
        }

        genres.append(Genre(name: name, stationCount: ShoutcastXMLParser.count(count)))
    }
}

private final class StationParserDelegate: NSObject, XMLParserDelegate {
    private(set) var stations: [Station] = []

    func parser(
        _: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes attributeDict: [String: String] = [:],
    ) {
        // Locale-independent for the same reason as the genre parser above.
        // The name is checked after clean-up, as the Radio-Browser mapping
        // does: `[HD]` alone cleans up to nothing, and a station with no name
        // is a blank row.
        guard elementName.caseInsensitiveCompare("station") == .orderedSame,
              let id = ShoutcastXMLParser.trimmed(attributeDict["id"]),
              let name = attributeDict["name"].map(StationNameFormatter.normalize),
              name.isEmpty == false else {
            return
        }

        let genre = ShoutcastXMLParser.genre(attributeDict["genre"])
        // A count below zero is no count; a bitrate of zero is unknown.
        let listeners = ShoutcastXMLParser.count(attributeDict["lc"])
            ?? ShoutcastXMLParser.count(attributeDict["listeners"]) ?? 0
        let bitrate = ShoutcastXMLParser.count(attributeDict["br"]).flatMap { $0 > 0 ? $0 : nil }

        stations.append(
            Station(
                id: Station.ID(id),
                name: name,
                genre: genre,
                listenerCount: listeners,
                bitrate: bitrate,
            ),
        )
    }
}
