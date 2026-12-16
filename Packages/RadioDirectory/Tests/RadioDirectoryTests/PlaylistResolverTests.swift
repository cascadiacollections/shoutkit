import Foundation
@testable import RadioDirectory
import Testing

// `PlaylistResolver`'s limits, ported from shoutkit-android#383's
// `PlaylistResolverTest` and the extension's `resolveStreams` tests
// (shoutkit-browser-extension#287) over a fake network and clock.

/// A clock whose time moves only when a test says so. Sleeping never ends
/// on its own; it ends when cancelled.
final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Self {
            Instant(offset: offset + duration)
        }

        func duration(to other: Self) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private let lock = NSLock()
    private var current = Instant(offset: .zero)

    var now: Instant {
        lock.withLock { current }
    }

    var minimumResolution: Duration {
        .zero
    }

    func advance(by duration: Duration) {
        lock.withLock { current = current.advanced(by: duration) }
    }

    func sleep(until _: Instant, tolerance _: Duration?) async throws {
        try await Task.sleep(for: .seconds(3600))
    }
}

/// Serves `routes`; an unknown URL is unreachable. Every request is recorded.
final class FakePlaylistNetwork: PlaylistSource, @unchecked Sendable {
    private let lock = NSLock()
    private let routes: [String: PlaylistResponse]
    private var recorded: [String] = []
    private let onFetch: @Sendable () -> Void

    init(_ routes: [String: PlaylistResponse], onFetch: @escaping @Sendable () -> Void = {}) {
        self.routes = routes
        self.onFetch = onFetch
    }

    var requests: [String] {
        lock.withLock { recorded }
    }

    func fetch(_ url: URL, timeout _: Duration) async -> PlaylistResponse {
        lock.withLock { recorded.append(url.absoluteString) }
        onFetch()
        return routes[url.absoluteString] ?? .unreachable
    }
}

private let top = "https://radio.example/listen.pls"

private func body(_ text: String, _ finalURL: String) throws -> PlaylistResponse {
    try .body(text, finalURL: url(finalURL))
}

private func streams(_ urls: String...) throws -> PlaylistResolution {
    try .streams(urls.map(url))
}

private func resolve(
    _ link: String,
    on network: FakePlaylistNetwork,
    clock: ManualClock = ManualClock(),
) async throws -> PlaylistResolution {
    try await PlaylistResolver(source: network, clock: clock).resolve(url(link))
}

@Test
func `turns a PLS into its streams, at most five`() async throws {
    let network = try FakePlaylistNetwork([top: body(playlistFixture("somafm-groovesalad.pls"), top)])
    let result = try await resolve(top, on: network)
    guard case let .streams(urls) = result else {
        Issue.record("Expected streams, got \(result)")
        return
    }
    #expect(urls.count == PlaylistResolver.maximumEntries)
    #expect(urls.first?.absoluteString == "https://ice1.somafm.com/groovesalad-128-mp3")
}

@Test
func `a server that sends audio at a playlist name is the stream`() async throws {
    #expect(try await resolve(top, on: FakePlaylistNetwork([top: .media])) == .notPlaylist)
}

@Test
func `a URL the player may not open is never requested`() async throws {
    let network = FakePlaylistNetwork([:])
    for link in ["content://media/x.pls", "http://user:pw@a.example/x.pls", "file:///x.pls"] {
        #expect(try await resolve(link, on: network) == .notPlaylist, "\(link)")
    }
    #expect(network.requests.isEmpty)
}

@Test
func `follows nested playlists two levels deep and no further`() async throws {
    let network = try FakePlaylistNetwork([
        "https://a.example/0.m3u": body("https://a.example/1.pls", "https://a.example/0.m3u"),
        "https://a.example/1.pls": body("[playlist]\nFile1=https://a.example/2.xspf", "https://a.example/1.pls"),
        "https://a.example/2.xspf": body(
            "<playlist><trackList><track><location>https://a.example/3.asx</location></track>"
                + "<track><location>https://a.example/two-deep.mp3</location></track></trackList></playlist>",
            "https://a.example/2.xspf",
        ),
        "https://a.example/3.asx": body(
            "<asx><entry><ref href=\"https://a.example/too-deep.mp3\"/></entry></asx>",
            "https://a.example/3.asx",
        ),
    ])
    #expect(try await resolve("https://a.example/0.m3u", on: network) == streams("https://a.example/two-deep.mp3"))
    #expect(network.requests.contains("https://a.example/3.asx") == false)
}

@Test
func `tries at most five entries, nested ones included`() async throws {
    var routes = try [top: body((0 ..< 40).map { "https://a.example/nested-\($0).m3u" }.joined(separator: "\n"), top)]
    for index in 0 ..< 40 {
        let link = "https://a.example/nested-\(index).m3u"
        routes[link] = try body((0 ..< 10).map { "https://a.example/\(index)-\($0).mp3" }.joined(separator: "\n"), link)
    }
    let network = FakePlaylistNetwork(routes)
    #expect(try await resolve(top, on: network) == streams(
        "https://a.example/0-0.mp3",
        "https://a.example/0-1.mp3",
        "https://a.example/0-2.mp3",
        "https://a.example/0-3.mp3",
    ))
    #expect(network.requests.count == 2)
}

@Test
func `rejects a playlist that points to itself`() async throws {
    let pls = "[playlist]\nFile1=\(top)\nFile2=\(top)#again\nFile3=listen.pls"
    let network = try FakePlaylistNetwork([top: body(pls, top)])
    #expect(try await resolve(top, on: network) == .failed(.noStream))
    #expect(network.requests == [top])
}

@Test
func `a playlist redirected elsewhere is not fetched again from its new home`() async throws {
    let moved = "https://cdn.example/listen.pls"
    let network = try FakePlaylistNetwork([top: body("[playlist]\nFile1=\(moved)", moved)])
    #expect(try await resolve(top, on: network) == .failed(.noStream))
    #expect(network.requests == [top])
}

@Test
func `stops a loop between two playlists`() async throws {
    let network = try FakePlaylistNetwork([
        "https://a.example/a.m3u": body("https://a.example/b.m3u", "https://a.example/a.m3u"),
        "https://a.example/b.m3u": body("https://a.example/a.m3u", "https://a.example/b.m3u"),
    ])
    #expect(try await resolve("https://a.example/a.m3u", on: network) == .failed(.noStream))
    #expect(network.requests.count == 2)
}

@Test
func `resolves relative entries against the playlist's final URL`() async throws {
    let network = try FakePlaylistNetwork([top: body("live.mp3\n/root.aac", "https://cdn.example/lists/live.m3u")])
    #expect(try await resolve(top, on: network) == streams(
        "https://cdn.example/lists/live.mp3",
        "https://cdn.example/root.aac",
    ))
}

@Test
func `a body over the cap is too large`() async throws {
    #expect(try await resolve(top, on: FakePlaylistNetwork([top: .tooLarge])) == .failed(.tooLarge))
}

@Test
func `a nested playlist over the cap is too large when nothing else plays`() async throws {
    let nested = "https://a.example/big.pls"
    let network = try FakePlaylistNetwork([top: body(nested, top), nested: .tooLarge])
    #expect(try await resolve(top, on: network) == .failed(.tooLarge))
}

@Test
func `real HLS at a playlist name is played as HLS, never read as a list`() async throws {
    let link = "https://a.example/bbc_radio_one.m3u"
    let network = try FakePlaylistNetwork([link: body(playlistFixture("bbc-hls-master.m3u8"), link)])
    #expect(try await resolve(link, on: network) == .hls)
}

@Test
func `HLS entries are opened as HLS without a request`() async throws {
    let network = try FakePlaylistNetwork([top: body("[playlist]\nFile1=https://a.example/live/master.m3u8", top)])
    #expect(try await resolve(top, on: network) == streams("https://a.example/live/master.m3u8"))
    #expect(network.requests == [top])
}

@Test
func `a nested playlist that is HLS becomes an HLS stream`() async throws {
    let nested = "https://a.example/live.m3u"
    let network = try FakePlaylistNetwork([
        top: body(nested, top),
        nested: body(playlistFixture("bbc-hls-master.m3u8"), nested),
    ])
    #expect(try await resolve(top, on: network) == streams(nested))
}

@Test
func `a nested playlist that answers with audio is a stream`() async throws {
    let nested = "https://a.example/listen.m3u"
    let network = try FakePlaylistNetwork([top: body(nested, top), nested: .media])
    #expect(try await resolve(top, on: network) == streams(nested))
}

@Test
func `an unreachable playlist or error page is unreachable`() async throws {
    #expect(try await resolve(top, on: FakePlaylistNetwork([:])) == .failed(.unreachable))
    let nested = "https://a.example/gone.pls"
    #expect(try await resolve(top, on: FakePlaylistNetwork([top: body(nested, top)])) == .failed(.unreachable))
}

@Test
func `gives up once the deadline has passed`() async throws {
    var routes: [String: PlaylistResponse] = [:]
    for index in 0 ..< 5 {
        let link = "https://a.example/\(index).m3u"
        routes[link] = try body("https://a.example/\(index + 1).m3u\nhttps://a.example/s\(index).mp3", link)
    }
    let clock = ManualClock()
    let network = FakePlaylistNetwork(routes) { clock.advance(by: PlaylistResolver.defaultTimeout / 2) }
    // The second request ends past the deadline; nothing it found is walked.
    #expect(try await resolve("https://a.example/0.m3u", on: network, clock: clock) == .failed(.unreachable))
    #expect(network.requests.count == 2)
}

@Test
func `entries found before the deadline are kept`() async throws {
    let nested = "https://a.example/slow.pls"
    let clock = ManualClock()
    let routes = try [top: body("https://a.example/s.mp3\n\(nested)", top), nested: PlaylistResponse.unreachable]
    let network = FakePlaylistNetwork(routes) {
        clock.advance(by: PlaylistResolver.defaultTimeout / 2)
    }
    #expect(try await resolve(top, on: network, clock: clock) == streams("https://a.example/s.mp3"))
}

/// The extension's "gives up even if fetch ignores the abort signal": a
/// request that never answers costs the deadline, not forever.
@Test
func `gives up on a source that never answers`() async throws {
    struct Silent: PlaylistSource {
        func fetch(_ url: URL, timeout _: Duration) async -> PlaylistResponse {
            // Ignores cancellation on purpose, and answers long after the deadline.
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    continuation.resume(returning: .body("https://a.example/late.mp3", finalURL: url))
                }
            }
        }
    }
    let resolver = PlaylistResolver(source: Silent(), clock: ContinuousClock(), timeout: .milliseconds(50))
    #expect(try await resolver.resolve(url(top)) == .failed(.unreachable))
}

@Test
func `a cancelled resolution stops between requests`() async throws {
    final class Holder: @unchecked Sendable {
        var task: Task<PlaylistResolution, any Error>?
    }
    let holder = Holder()
    let network = try FakePlaylistNetwork([top: body("https://a.example/a.pls", top)]) {
        holder.task?.cancel()
    }
    let started = AsyncStream.makeStream(of: Void.self)
    let task = Task {
        for await _ in started.stream {
            break
        }
        return try await resolve(top, on: network)
    }
    holder.task = task
    started.continuation.yield()
    await #expect(throws: CancellationError.self) {
        try await task.value
    }
    #expect(network.requests == [top])
}
