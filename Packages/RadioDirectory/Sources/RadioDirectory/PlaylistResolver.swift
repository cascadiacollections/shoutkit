import Foundation

/// What one playlist request answered with.
public enum PlaylistResponse: Equatable, Sendable {
    /// A text body of at most ``StreamPlaylists/maximumBytes``, and the URL it
    /// came from after redirects.
    case body(String, finalURL: URL)
    /// The server sent audio (a media Content-Type, or binary first bytes):
    /// the URL is the stream.
    case media
    /// Larger than ``StreamPlaylists/maximumBytes``, by Content-Length or by
    /// what was read.
    case tooLarge
    /// No answer, an HTTP error, an HTML page, or the deadline passed.
    case unreachable
}

/// Fetches a playlist.
public protocol PlaylistSource: Sendable {
    /// Requests `url`, giving up after `timeout`.
    func fetch(_ url: URL, timeout: Duration) async -> PlaylistResponse
}

/// Why a playlist gave the player nothing to try.
public enum PlaylistFailure: Equatable, Sendable {
    /// Every entry was refused (scheme, credentials, not a URL) or led nowhere.
    case noStream
    /// The playlist was over ``StreamPlaylists/maximumBytes``.
    case tooLarge
    /// The playlist, or every nested one, could not be loaded in time.
    case unreachable
}

/// What a station URL turned out to be once its playlist was read.
public enum PlaylistResolution: Equatable, Sendable {
    /// Stream URLs to try in order, at most ``PlaylistResolver/maximumEntries``. Never empty.
    case streams([URL])
    /// The server answered with audio: the URL is the stream itself.
    case notPlaylist
    /// The body is HLS (`#EXT-X-` tags): the URL is an HLS stream.
    case hls
    /// The playlist yielded nothing to try.
    case failed(PlaylistFailure)
}

/// Turns a station's playlist URL into the stream URLs to try, following
/// nested playlists.
///
/// The limits are the browser extension's and Android's
/// (shoutkit-browser-extension#287, shoutkit-android#383):
/// - nesting at most ``maximumNesting`` levels below the station's own playlist;
/// - ``maximumEntries`` entries tried in all, nested ones included, so at most
///   `1 + maximumEntries` requests;
/// - one deadline for every request together, 10 seconds as on Android;
/// - a playlist that points to itself, or a loop between playlists, is skipped.
///
/// HLS plays here, unlike in the extension: an `.m3u8` entry is a stream
/// without a request, and a nested playlist whose body is HLS is played by
/// its URL. A plain list is never treated as HLS, and HLS is never read as a
/// plain list.
public struct PlaylistResolver: Sendable {
    /// Entries tried per play, nested playlists included.
    public static let maximumEntries = 5
    /// A playlist may point to a playlist that points to a playlist; no deeper.
    public static let maximumNesting = 2
    /// Deadline for the whole resolution. The extension allows 8 s; phones and
    /// watches keep Android's 10 s, since they often start on a slow network.
    public static let defaultTimeout: Duration = .seconds(10)

    private let source: any PlaylistSource
    private let clock: any Clock<Duration>
    private let timeout: Duration
    private let maximumEntries: Int

    public init(
        source: any PlaylistSource,
        clock: any Clock<Duration> = ContinuousClock(),
        timeout: Duration = Self.defaultTimeout,
        maximumEntries: Int = Self.maximumEntries,
    ) {
        self.source = source
        self.clock = clock
        self.timeout = timeout
        self.maximumEntries = max(maximumEntries, 1)
    }

    /// Resolves playlist `url`. Throws only when the task is cancelled, which
    /// is checked between requests.
    public func resolve(_ url: URL) async throws(CancellationError) -> PlaylistResolution {
        guard StreamPlaylists.isPlayableStreamURL(url) else { return .notPlaylist }
        let deadline = PlaylistDeadline(on: clock, after: timeout)
        let response = await fetch(url, before: deadline)
        if Task.isCancelled {
            throw CancellationError()
        }
        switch response {
        case let .body(text, finalURL):
            return try await walk(url, text: text, finalURL: finalURL, deadline: deadline)
        case .media:
            return .notPlaylist
        case .tooLarge:
            return .failed(.tooLarge)
        case .unreachable:
            return .failed(.unreachable)
        }
    }

    /// Walks the entries of the station's own playlist at `url`.
    private func walk(
        _ url: URL,
        text: String,
        finalURL: URL,
        deadline: PlaylistDeadline,
    ) async throws(CancellationError) -> PlaylistResolution {
        let entries = StreamPlaylists.entries(in: text, base: finalURL)
        if entries.isHLS {
            return .hls
        }
        var walk = PlaylistWalk(budget: maximumEntries, deadline: deadline)
        walk.seen = [StreamPlaylists.key(of: url), StreamPlaylists.key(of: finalURL)]
        try await walk.visit(entries.urls, depth: 1, resolver: self)
        if walk.streams.isEmpty == false {
            return .streams(walk.streams)
        }
        if walk.wasUnreachable || deadline.hasPassed {
            return .failed(.unreachable)
        }
        return .failed(walk.wasTooLarge ? .tooLarge : .noStream)
    }

    /// One request, bounded by the deadline even if the source ignores its
    /// timeout and cancellation.
    func fetch(_ url: URL, before deadline: PlaylistDeadline) async -> PlaylistResponse {
        let remaining = deadline.remaining
        guard remaining > .zero else { return .unreachable }
        let (responses, continuation) = AsyncStream.makeStream(of: PlaylistResponse.self)
        let source = source
        let request = Task {
            continuation.yield(await source.fetch(url, timeout: remaining))
        }
        let timer = Task {
            try? await deadline.sleep()
            continuation.yield(.unreachable)
        }
        defer {
            request.cancel()
            timer.cancel()
            continuation.finish()
        }
        for await response in responses {
            return response
        }
        // Cancelled while waiting.
        return .unreachable
    }
}

/// The state of one resolution's walk through nested playlists.
private struct PlaylistWalk {
    var budget: Int
    let deadline: PlaylistDeadline
    var seen: Set<String> = []
    var streams: [URL] = []
    var wasUnreachable = false
    var wasTooLarge = false

    mutating func visit(_ urls: [URL], depth: Int, resolver: PlaylistResolver) async throws(CancellationError) {
        for url in urls {
            if budget <= 0 || deadline.hasPassed {
                return
            }
            if Task.isCancelled {
                throw CancellationError()
            }
            // The playlist itself, or one that led here.
            guard seen.insert(StreamPlaylists.key(of: url)).inserted else { continue }
            budget -= 1
            switch StreamPlaylists.kind(of: url) {
            case .direct, .hls:
                streams.append(url)
            case .playlist where depth <= PlaylistResolver.maximumNesting:
                try await follow(url, depth: depth, resolver: resolver)
            case .playlist:
                break
            }
        }
    }

    private mutating func follow(_ url: URL, depth: Int, resolver: PlaylistResolver) async throws(CancellationError) {
        switch await resolver.fetch(url, before: deadline) {
        case let .body(text, finalURL):
            seen.insert(StreamPlaylists.key(of: finalURL))
            let entries = StreamPlaylists.entries(in: text, base: finalURL)
            if entries.isHLS {
                streams.append(url)
            } else {
                try await visit(entries.urls, depth: depth + 1, resolver: resolver)
            }
        case .media:
            streams.append(url)
        case .tooLarge:
            wasTooLarge = true
        case .unreachable:
            wasUnreachable = true
        }
    }
}

/// One instant on an injected clock, for every request of a resolution.
struct PlaylistDeadline: Sendable {
    private let remainingTime: @Sendable () -> Duration
    private let sleepUntil: @Sendable () async throws -> Void

    init(on clock: any Clock<Duration>, after timeout: Duration) {
        (remainingTime, sleepUntil) = Self.measure(clock, timeout)
    }

    var remaining: Duration {
        remainingTime()
    }

    var hasPassed: Bool {
        remaining <= .zero
    }

    /// Returns at the deadline, or throws when cancelled first.
    func sleep() async throws {
        try await sleepUntil()
    }

    private static func measure(
        _ clock: some Clock<Duration>,
        _ timeout: Duration,
    ) -> (@Sendable () -> Duration, @Sendable () async throws -> Void) {
        let end = clock.now.advanced(by: timeout)
        return ({ clock.now.duration(to: end) }, { try await clock.sleep(until: end, tolerance: nil) })
    }
}
