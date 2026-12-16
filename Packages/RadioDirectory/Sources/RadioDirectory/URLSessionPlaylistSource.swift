import Foundation

/// ``PlaylistSource`` over `URLSession`, reading at most
/// ``StreamPlaylists/maximumBytes`` and stopping at the first sign that the
/// answer is audio rather than a list. ``PlaylistResponseReader`` holds the
/// rules; this only moves bytes.
///
/// Not in `Fuzz/`: `URLSession.bytes(for:)` is not in Foundation on Linux.
public struct URLSessionPlaylistSource: PlaylistSource {
    private let session: URLSession
    private let userAgent: String
    private let maximumBytes: Int

    public init(
        session: URLSession = .shared,
        userAgent: String = RadioBrowserDirectoryClient.defaultUserAgent,
        maximumBytes: Int = StreamPlaylists.maximumBytes,
    ) {
        self.session = session
        self.userAgent = userAgent
        self.maximumBytes = maximumBytes
    }

    public func fetch(_ url: URL, timeout: Duration) async -> PlaylistResponse {
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: max(seconds, 1))
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        // A station's playlist has no business with the listener's cookies.
        request.httpShouldHandleCookies = false
        do {
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { return .unreachable }
            var reader = PlaylistResponseReader(maximumBytes: maximumBytes)
            if let verdict = reader.verdict(
                statusCode: http.statusCode,
                contentType: http.value(forHTTPHeaderField: "Content-Type"),
                contentLength: http.expectedContentLength,
            ) {
                return verdict
            }
            for try await byte in bytes {
                if let verdict = reader.append(contentsOf: CollectionOfOne(byte)) {
                    return verdict
                }
            }
            return reader.finish(finalURL: http.url, requestedURL: url)
        } catch {
            return .unreachable
        }
    }
}

public extension PlaylistResolver {
    /// A resolver over `URLSession.shared`, with the default limits: what the
    /// apps give their `PlaybackController`.
    static var live: PlaylistResolver {
        PlaylistResolver(source: URLSessionPlaylistSource())
    }
}
