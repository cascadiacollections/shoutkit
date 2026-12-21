import Foundation
@testable import Playback
import RadioDirectory
import Testing

// Playlist stations in the controller: the entries are tried in order before
// anything plays, without spending the reconnect budget; after the last, the
// budget's reconnect starts again from the first; once one plays, the station
// stays on it. A URL with no playlist name that fails as unreadable is read
// once as a playlist. The rules are shoutkit-android#383's.

/// Serves canned playlist responses and records what was asked.
private final class CannedPlaylists: PlaylistSource, @unchecked Sendable {
    private let lock = NSLock()
    private let routes: [String: PlaylistResponse]
    private var recorded: [String] = []

    init(_ routes: [String: PlaylistResponse]) {
        self.routes = routes
    }

    var requests: [String] {
        lock.withLock { recorded }
    }

    func fetch(_ url: URL, timeout _: Duration) async -> PlaylistResponse {
        lock.withLock { recorded.append(url.absoluteString) }
        return routes[url.absoluteString] ?? .unreachable
    }
}

private let playlistLink = "https://radio.example/listen.pls"
private let somaFM = """
[playlist]\r
NumberOfEntries=3\r
File1=https://ice1.example.com/live\r
File2=https://ice2.example.com/live\r
File3=https://ice3.example.com/live\r
"""
private let first = "https://ice1.example.com/live"
private let second = "https://ice2.example.com/live"
private let third = "https://ice3.example.com/live"

private func playlistStation(_ link: String = playlistLink) -> Station {
    Station(id: "pls", name: "Playlist", genre: "Indie", listenerCount: 0, preferredStreamURL: URL(string: link))
}

@MainActor
private func makePlaylistController(
    _ source: CannedPlaylists,
    link: String = playlistLink,
    output: FakeAudioOutput,
    clock: any Clock<Duration> = ContinuousClock(),
    resolves: Bool = true,
) -> PlaybackController {
    PlaybackController(
        directory: BundledRadioDirectory(stations: [playlistStation(link)]),
        output: output,
        nowPlayingCenter: NowPlayingPresenterSpy(),
        maxReconnectAttempts: 1,
        reconnectBaseDelay: .milliseconds(10),
        clock: clock,
        playlistResolver: resolves ? PlaylistResolver(source: source) : nil,
    )
}

private func body(_ text: String, at link: String = playlistLink) -> PlaylistResponse {
    .body(text, finalURL: URL(string: link) ?? URL(fileURLWithPath: "/"))
}

@MainActor
struct PlaybackPlaylistTests {
    @Test func `a playlist station plays its first entry`() async {
        let source = CannedPlaylists([playlistLink: body(somaFM)])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, output: output)

        controller.play(playlistStation())
        await waitForStart(output)

        #expect(output.startedURLs.map(\.absoluteString) == [first])
        #expect(source.requests == [playlistLink])
    }

    @Test func `a failing entry hands over to the next without spending the budget`() async {
        let source = CannedPlaylists([playlistLink: body(somaFM)])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, output: output)

        controller.play(playlistStation())
        await waitForStart(output)
        output.emit(.failed(.stationNotAvailable(errorCode: 404)))
        await waitForStart(output, count: 2)
        #expect(controller.isReconnecting == false)
        output.emit(.failed(.streamFailed("refused")))
        await waitForStart(output, count: 3)
        #expect(output.startedURLs.map(\.absoluteString) == [first, second, third])
        #expect(controller.reconnectAttempts == 0)

        // After the last entry, the one reconnect starts again from the first.
        output.emit(.failed(.streamFailed("refused")))
        #expect(controller.isReconnecting)
        await waitForStart(output, count: 4)
        #expect(output.startedURLs.last?.absoluteString == first)
        #expect(source.requests == [playlistLink], "a reconnect reuses the playlist")

        // The reconnect walks the list again, then the budget is spent.
        output.emit(.failed(.streamFailed("refused")))
        await waitForStart(output, count: 5)
        output.emit(.failed(.streamFailed("refused")))
        await waitForStart(output, count: 6)
        output.emit(.failed(.streamFailed("refused")))
        #expect(controller.state == .failed(.streamFailed("refused")))
        #expect(output.startedURLs.count == 6)
    }

    @Test func `once an entry plays, the station stays on it`() async {
        let source = CannedPlaylists([playlistLink: body(somaFM)])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, output: output)

        controller.play(playlistStation())
        await waitForStart(output)
        output.emit(.failed(.streamFailed("refused")))
        await waitForStart(output, count: 2)
        output.emit(.playing)
        output.emit(.failed(.streamFailed("dropped")))
        #expect(controller.isReconnecting)
        await waitForStart(output, count: 3)
        #expect(output.startedURLs.map(\.absoluteString) == [first, second, second])
    }

    @Test func `a stall before anything played moves to the next entry`() async {
        let source = CannedPlaylists([playlistLink: body(somaFM)])
        let output = FakeAudioOutput()
        let controller = PlaybackController(
            directory: BundledRadioDirectory(stations: [playlistStation()]),
            output: output,
            nowPlayingCenter: NowPlayingPresenterSpy(),
            stallTimeout: .milliseconds(20),
            playlistResolver: PlaylistResolver(source: source),
        )

        controller.play(playlistStation())
        await waitForStart(output)
        output.emit(.buffering)
        await waitForStart(output, count: 2)
        // The second entry is still buffering. Leaving it that way lets the
        // 20 ms stall timeout fall through to the third URL before the
        // assertion runs.
        output.emit(.playing)
        #expect(output.startedURLs.map(\.absoluteString) == [first, second])
        #expect(controller.reconnectAttempts == 0)
    }

    // shoutkit-browser-extension#290: an entry whose player never settles
    // (no buffering, no failure) held up the fall-over for good.
    @Test func `an entry that never reports a status moves to the next entry`() async {
        let source = CannedPlaylists([playlistLink: body(somaFM)])
        let output = FakeAudioOutput()
        let controller = PlaybackController(
            directory: BundledRadioDirectory(stations: [playlistStation()]),
            output: output,
            nowPlayingCenter: NowPlayingPresenterSpy(),
            stallTimeout: .milliseconds(20),
            playlistResolver: PlaylistResolver(source: source),
        )

        controller.play(playlistStation())
        await waitForStart(output, count: 3)
        #expect(output.startedURLs.map(\.absoluteString) == [first, second, third])
        #expect(controller.reconnectAttempts == 0)
    }

    @Test func `log lines name a stream by its host alone`() throws {
        let url = try #require(URL(string: "https://user:pw@ice1.example.com:8443/k/abc123/live.mp3?token=secret#x"))
        #expect(url.playbackLogLabel == "ice1.example.com:8443")
        #expect(try #require(URL(string: "https://ice1.example.com/live?sid=1")).playbackLogLabel == "ice1.example.com")
        #expect(try #require(URL(string: "file:///live.mp3")).playbackLogLabel == "(no host)")
    }

    @Test func `an IPv6 host keeps its brackets in a log line`() throws {
        #expect(try #require(URL(string: "http://[2001:db8::1]:8000/live")).playbackLogLabel == "[2001:db8::1]:8000")
        #expect(try #require(URL(string: "http://[2001:db8::1]/live")).playbackLogLabel == "[2001:db8::1]")
        #expect(try #require(URL(string: "http://[::1]:8000/live?token=secret")).playbackLogLabel == "[::1]:8000")
    }

    @Test func `without a resolver a playlist URL is played as it is`() async {
        let source = CannedPlaylists([playlistLink: body(somaFM)])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, output: output, resolves: false)

        controller.play(playlistStation())
        await waitForStart(output)
        #expect(output.startedURLs.map(\.absoluteString) == [playlistLink])
        #expect(source.requests.isEmpty)
    }

    @Test func `a playlist that yields nothing plays its own URL`() async {
        let source = CannedPlaylists([playlistLink: body("[playlist]\nFile1=ftp://a.example/x\n")])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, output: output)

        controller.play(playlistStation())
        await waitForStart(output)
        #expect(output.startedURLs.map(\.absoluteString) == [playlistLink])
    }

    @Test func `an unreachable playlist is read again on the reconnect`() async {
        let source = CannedPlaylists([:])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, output: output)

        controller.play(playlistStation())
        await waitForStart(output)
        output.emit(.failed(.streamFailed("not audio")))
        await waitForStart(output, count: 2)
        #expect(source.requests == [playlistLink, playlistLink])
    }

    @Test func `an unnamed URL that fails as unreadable is read once as a playlist`() async {
        let link = "https://radio.example/listen"
        let source = CannedPlaylists([link: body(somaFM, at: link)])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, link: link, output: output)

        controller.play(playlistStation(link))
        await waitForStart(output)
        #expect(source.requests.isEmpty, "a plain URL plays without a request")
        output.emit(.failed(.streamFailed("unknown format")))
        #expect(controller.isReconnecting)
        await waitForStart(output, count: 2)
        #expect(output.startedURLs.map(\.absoluteString) == [link, first])
        #expect(source.requests == [link])
        #expect(controller.reconnectAttempts == 0)
    }

    @Test func `an unnamed URL that is not a playlist goes to the budget, and is checked only once`() async {
        let link = "https://radio.example/listen"
        let source = CannedPlaylists([link: .media])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, link: link, output: output)

        controller.play(playlistStation(link))
        await waitForStart(output)
        output.emit(.failed(.streamFailed("unknown format")))
        await waitForStart(output, count: 2)
        #expect(controller.reconnectAttempts == 1)
        output.emit(.failed(.streamFailed("unknown format")))
        #expect(controller.state == .failed(.streamFailed("unknown format")))
        #expect(source.requests == [link])
    }

    @Test(arguments: [
        ("https://radio.example/live.mp3", PlaybackError.streamFailed("unknown format")),
        ("https://radio.example/listen", .stationNotAvailable(errorCode: 404)),
        ("https://radio.example/listen", .noInternet),
    ])
    func `other failures are not checked for a playlist`(link: String, error: PlaybackError) async {
        let source = CannedPlaylists([link: body(somaFM, at: link)])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, link: link, output: output)

        controller.play(playlistStation(link))
        await waitForStart(output)
        output.emit(.failed(error))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(source.requests.isEmpty)
    }

    @Test func `a fresh play reads the playlist again`() async {
        let source = CannedPlaylists([playlistLink: body(somaFM)])
        let output = FakeAudioOutput()
        let controller = makePlaylistController(source, output: output)

        controller.play(playlistStation())
        await waitForStart(output)
        controller.play(playlistStation())
        await waitForStart(output, count: 2)
        #expect(source.requests == [playlistLink, playlistLink])
    }
}
