import Foundation
@testable import RadioDirectory
import Testing

/// Answers every request with one body and status, recording what was asked.
private actor FixedTransport: HTTPTransporting {
    private let status: Int
    private let body: String
    private(set) var requestedURLs: [URL] = []

    init(status: Int = 200, body: String = "") {
        self.status = status
        self.body = body
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url ?? URL(fileURLWithPath: "/")
        requestedURLs.append(url)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        return (Data(body.utf8), response ?? URLResponse())
    }
}

// MARK: - Parsing input

@Test
func `stream URL keeps an explicit http or https scheme`() throws {
    #expect(try CustomStation.streamURL(from: "http://radio.example.com:8000/live").absoluteString
        == "http://radio.example.com:8000/live")
    #expect(try CustomStation.streamURL(from: "HTTPS://radio.example.com/a.aac").host() == "radio.example.com")
}

@Test
func `stream URL trims whitespace and assumes https without a scheme`() throws {
    let url = try CustomStation.streamURL(from: "  radio.example.com/stream.mp3 \n")
    #expect(url.absoluteString == "https://radio.example.com/stream.mp3")
}

@Test
func `stream URL assumes https when a URL appears only later in the address`() throws {
    let url = try CustomStation.streamURL(from: "radio.example.com/listen?ref=https://x.example.com")
    #expect(url.host() == "radio.example.com")
    #expect(url.scheme == "https")
}

@Test
func `stream URL rejects empty input`() {
    #expect(throws: CustomStation.InputError.empty) {
        try CustomStation.streamURL(from: "   ")
    }
}

@Test(arguments: ["ftp://radio.example.com/a.mp3", "file:///tmp/a.mp3", "rtsp://radio.example.com/live"])
func `stream URL rejects other schemes`(input: String) {
    #expect(throws: CustomStation.InputError.unsupportedScheme) {
        try CustomStation.streamURL(from: input)
    }
}

/// `[]` reads as a host to `URLComponents`, and the URL built from it has none.
@Test(arguments: ["https://", "http:///path", "not a url at all", "[]", "http://[]/live"])
func `stream URL rejects input with no host`(input: String) {
    #expect(throws: CustomStation.InputError.invalidURL) {
        try CustomStation.streamURL(from: input)
    }
}

// MARK: - Building the station

@Test
func `station uses the given name and the host as subtitle`() throws {
    let url = try #require(URL(string: "https://www.radio.example.com/live.aac"))
    let station = CustomStation.station(name: "  My Station ", streamURL: url, id: "custom-1")

    #expect(station.id == "custom-1")
    #expect(station.name == "My Station")
    #expect(station.genre == "radio.example.com")
    #expect(station.preferredStreamURL == url)
}

@Test(arguments: ["www.", "WwW."])
func `station falls back to the host when the name is blank`(prefix: String) throws {
    let url = try #require(URL(string: "http://\(prefix)radio.example.com:8000/live"))
    let station = CustomStation.station(name: " ", streamURL: url)

    #expect(station.name == "radio.example.com")
    #expect(station.genre == "radio.example.com")
    #expect(station.preferredStreamURL == url)
}

/// Dropping `www.` from a host that is only `www.` left the station unnamed.
@Test
func `station keeps a host that is nothing but the www prefix`() throws {
    let url = try #require(URL(string: "https://www./live"))
    let station = CustomStation.station(name: "", streamURL: url)

    #expect(station.name == "www.")
    #expect(station.genre == "www.")
}

@Test
func `custom ids are prefixed, unique, and never parse as a UUID`() {
    let first = CustomStation.makeID()
    let second = CustomStation.makeID()

    #expect(CustomStation.isCustom(first))
    #expect(first != second)
    // RadioBrowserDirectoryClient.reportPlay only reports UUID ids.
    #expect(UUID(uuidString: first.rawValue) == nil)
    #expect(CustomStation.isCustom("a5314180-7573-4b46-aafc-51ed2d5b9e71") == false)
}

@Test
func `a custom station plays its own URL through the preferred directory`() async throws {
    let url = try #require(URL(string: "https://radio.example.com/live.mp3"))
    let station = CustomStation.station(name: "Mine", streamURL: url)
    let directory = PreferredRadioDirectory(base: BundledRadioDirectory(stations: []), preferredStations: [])

    let endpoint = try await directory.streamEndpoint(for: station)

    #expect(endpoint.url == url)
    #expect(endpoint.format == .mp3)
}

// MARK: - Playlists

@Test(arguments: [
    ("https://radio.example.com/listen.pls", true),
    ("https://radio.example.com/listen.M3U", true),
    ("https://radio.example.com/live.m3u8", false),
    ("https://radio.example.com/live.aac", false),
])
func `playlist detection`(urlString: String, isPlaylist: Bool) throws {
    let url = try #require(URL(string: urlString))
    #expect(CustomStation.isPlaylistURL(url) == isPlaylist)
}

@Test
func `a direct stream resolves to itself without a request`() async throws {
    let url = try #require(URL(string: "https://radio.example.com/live.aac"))
    let transport = FixedTransport()

    #expect(try await CustomStation.resolveStreamURL(for: url, transport: transport) == url)
    #expect(await transport.requestedURLs.isEmpty)
}

@Test
func `an http PLS playlist resolves to its first stream`() async throws {
    let url = try #require(URL(string: "http://radio.example.com/listen.pls"))
    let transport = FixedTransport(body: """
    [playlist]
    NumberOfEntries=2
    File1=http://edge1.example.com:8000/live
    Title1=Example
    File2=http://edge2.example.com:8000/live
    """)

    let resolved = try await CustomStation.resolveStreamURL(for: url, transport: transport)

    #expect(resolved.absoluteString == "http://edge1.example.com:8000/live")
    #expect(await transport.requestedURLs == [url])
}

@Test
func `an M3U playlist with a relative entry resolves against the playlist`() async throws {
    let url = try #require(URL(string: "http://radio.example.com/streams/listen.m3u"))
    let transport = FixedTransport(body: "#EXTM3U\n#EXTINF:-1,Example\nhttps://cdn.example.com/live.mp3\n")

    let resolved = try await CustomStation.resolveStreamURL(for: url, transport: transport)

    #expect(resolved.absoluteString == "https://cdn.example.com/live.mp3")
}

@Test
func `an M3U playlist with a path entry resolves against the playlist`() async throws {
    let url = try #require(URL(string: "http://radio.example.com/streams/listen.m3u"))
    let transport = FixedTransport(body: "#EXTM3U\n#EXTINF:-1,Example\nlive.mp3\n")

    let resolved = try await CustomStation.resolveStreamURL(for: url, transport: transport)

    #expect(resolved.absoluteString == "http://radio.example.com/streams/live.mp3")
}

@Test
func `a playlist that starts with a byte-order mark still resolves`() async throws {
    let url = try #require(URL(string: "http://radio.example.com/listen.m3u"))
    let transport = FixedTransport(body: "\u{FEFF}https://cdn.example.com/live.mp3\r\n")

    let resolved = try await CustomStation.resolveStreamURL(for: url, transport: transport)

    #expect(resolved.absoluteString == "https://cdn.example.com/live.mp3")
}

// An entry can carry a session token (`?token=`, `?sid=`) that expires.
// Saved as the favorite, it synced everywhere and then stopped playing, the
// bug shoutkit-browser-extension#290 fixed for its last station. Playback
// reads playlists itself now, so an https playlist is saved as the link the
// listener gave; it is still read once, to refuse one that names no stream.
@Test
func `an https playlist is saved as itself, not as an entry`() async throws {
    let url = try #require(URL(string: "https://radio.example.com/listen.pls"))
    let transport = FixedTransport(body: """
    [playlist]
    File1=https://edge1.example.com/live?token=abc123
    File2=https://edge2.example.com/live?token=abc123
    """)

    let resolved = try await CustomStation.resolveStreamURL(for: url, transport: transport)

    #expect(resolved == url)
    #expect(await transport.requestedURLs == [url])
}

// Apple TV and Apple Watch cannot read an http playlist (their ATS allows
// arbitrary loads for media only), so a favorite synced to them must be a
// stream. An owner decision is pending on widening ATS.
@Test
func `an http playlist is still saved as its first entry`() async throws {
    let url = try #require(URL(string: "http://radio.example.com/listen.m3u"))
    let transport = FixedTransport(body: "http://edge1.example.com:8000/live?token=abc123\n")

    let resolved = try await CustomStation.resolveStreamURL(for: url, transport: transport)

    #expect(resolved.absoluteString == "http://edge1.example.com:8000/live?token=abc123")
}

@Test
func `an HTML page served as a playlist is still an empty playlist`() async throws {
    let url = try #require(URL(string: "https://radio.example.com/listen.m3u"))
    let transport = FixedTransport(body: "<!DOCTYPE html>\n<html>\n<body>Not found</body>\n</html>\nerror\n")

    await #expect(throws: RadioDirectoryError.emptyPlaylist) {
        try await CustomStation.resolveStreamURL(for: url, transport: transport)
    }
}

@Test
func `a playlist naming no stream is an empty playlist`() async throws {
    let url = try #require(URL(string: "https://radio.example.com/listen.pls"))
    let transport = FixedTransport(body: "[playlist]\nNumberOfEntries=0\n")

    await #expect(throws: RadioDirectoryError.emptyPlaylist) {
        try await CustomStation.resolveStreamURL(for: url, transport: transport)
    }
}

@Test
func `a playlist HTTP failure surfaces its status`() async throws {
    let url = try #require(URL(string: "https://radio.example.com/listen.pls"))
    let transport = FixedTransport(status: 404)

    await #expect(throws: RadioDirectoryError.httpStatus(404)) {
        try await CustomStation.resolveStreamURL(for: url, transport: transport)
    }
}
