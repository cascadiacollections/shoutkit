import Foundation
@testable import RadioDirectory
import Testing

// How one playlist response is judged, after shoutkit-android#383's
// `OkHttpPlaylistSourceTest` and the extension's `fetchPlaylist` cases.

private let requested = URL(string: "https://radio.example/listen.pls")

@Test(arguments: [404, 500, 302, 199])
func `an HTTP error is unreachable`(status: Int) {
    let reader = PlaylistResponseReader()
    #expect(reader.verdict(statusCode: status, contentType: "audio/x-scpls", contentLength: 10) == .unreachable)
}

@Test
func `audio at a playlist name is the stream, and is not read`() {
    let reader = PlaylistResponseReader()
    #expect(reader.verdict(statusCode: 200, contentType: "audio/mpeg", contentLength: -1) == .media)
    #expect(reader.verdict(statusCode: 200, contentType: "application/ogg", contentLength: -1) == .media)
    // A playlist type wins over the media rule: ASX is served as video/x-ms-asf.
    #expect(reader.verdict(statusCode: 200, contentType: "video/x-ms-asf", contentLength: 100) == nil)
}

@Test
func `an HTML page is unreachable`() {
    let reader = PlaylistResponseReader()
    let html = reader.verdict(statusCode: 200, contentType: "text/html; charset=utf-8", contentLength: 100)
    #expect(html == .unreachable)
}

@Test
func `a declared Content-Length over the cap is refused without reading`() {
    let reader = PlaylistResponseReader()
    let length = Int64(StreamPlaylists.maximumBytes + 1)
    #expect(reader.verdict(statusCode: 200, contentType: "audio/x-mpegurl", contentLength: length) == .tooLarge)
    let atCap = Int64(StreamPlaylists.maximumBytes)
    #expect(reader.verdict(statusCode: 200, contentType: nil, contentLength: atCap) == nil)
}

@Test
func `an endless body is stopped at the cap`() {
    var reader = PlaylistResponseReader()
    let chunk = Array(repeating: UInt8(ascii: "a"), count: 1000)
    var verdict: PlaylistResponse?
    var chunks = 0
    while verdict == nil, chunks < 1000 {
        verdict = reader.append(contentsOf: chunk)
        chunks += 1
    }
    #expect(verdict == .tooLarge)
    #expect(chunks == StreamPlaylists.maximumBytes / 1000 + 1)
}

@Test
func `binary first bytes are a stream sent under a playlist name`() throws {
    var reader = PlaylistResponseReader()
    #expect(reader.append(contentsOf: [0xFF, 0xFB, 0x90, 0x00] + Array(repeating: 0x55, count: 600)) == .media)
    // A short body is checked when it ends.
    var short = PlaylistResponseReader()
    #expect(short.append(contentsOf: [0x49, 0x44, 0x33, 0x00]) == nil)
    #expect(try short.finish(finalURL: nil, requestedURL: #require(requested)) == .media)
}

@Test
func `a NUL after the first bytes is text, and decodes leniently`() throws {
    var reader = PlaylistResponseReader()
    let text = Array("[playlist]\nFile1=https://a.example/s\n".utf8)
    #expect(reader.append(contentsOf: text + Array(repeating: UInt8(ascii: " "), count: 600) + [0, 0xFF]) == nil)
    guard case let .body(body, _) = try reader.finish(finalURL: nil, requestedURL: #require(requested)) else {
        Issue.record("Expected a body")
        return
    }
    #expect(body.hasPrefix("[playlist]\nFile1=https://a.example/s"))
    #expect(body.hasSuffix("\u{0}\u{FFFD}"))
}

@Test
func `relative entries resolve against the URL after redirects`() throws {
    let requestedURL = try #require(requested)
    let moved = try url("https://cdn.example/lists/listen.pls")
    var reader = PlaylistResponseReader()
    _ = reader.append(contentsOf: Array("live.mp3".utf8))
    #expect(reader.finish(finalURL: moved, requestedURL: requestedURL) == .body("live.mp3", finalURL: moved))
    // A redirect the player may not follow leaves the URL asked for.
    let refused = try url("ftp://cdn.example/listen.pls")
    #expect(reader.finish(finalURL: refused, requestedURL: requestedURL) == .body("live.mp3", finalURL: requestedURL))
}
