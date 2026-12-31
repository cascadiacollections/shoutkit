import Foundation
@testable import RadioDirectory
import Testing

// The playlist parsers and entry rules, ported case for case from the browser
// extension's `test/playlist.test.mjs` (shoutkit-browser-extension#287) and
// shoutkit-android#383's `StreamPlaylistsTest`, so the three clients read the
// same files the same way. `Fixtures/Playlists` holds the extension's files
// byte for byte (CRLF and BOM included; see the `.gitattributes` beside them).

/// A playlist fixture, decoded as UTF-8 byte for byte.
func playlistFixture(_ name: String) throws -> String {
    let directory = try #require(Bundle.module.url(forResource: "Playlists", withExtension: nil))
    let data = try Data(contentsOf: directory.appendingPathComponent(name))
    // Fixtures are bytes as servers send them; decode as the reader does.
    // swiftlint:disable:next optional_data_string_conversion
    return String(decoding: data, as: UTF8.self)
}

func url(_ string: String) throws -> URL {
    try #require(URL(string: string))
}

private let base = URL(string: "https://radio.example/playlists/live.m3u")

private func entryURL(_ raw: String) -> String? {
    StreamPlaylists.entryURL(raw, base: base)?.absoluteString
}

private func entries(_ text: String, base: String = "https://radio.example/playlists/live.m3u") throws -> [String] {
    try StreamPlaylists.entries(in: text, base: url(base)).urls.map(\.absoluteString)
}

// MARK: - Detection

@Test(arguments: [
    ("http://a.example/listen.pls", PlaylistFormat.pls),
    ("http://a.example/LIVE.M3U?x=1", .m3u),
    ("http://a.example/s.xspf#x", .xspf),
    ("http://a.example/s.asx", .asx),
    ("http://a.example/s.wax", .asx),
    ("http://a.example/s.wvx", .asx),
])
func `names playlists by extension, ignoring query and case`(link: String, format: PlaylistFormat) throws {
    #expect(try StreamPlaylists.format(of: url(link)) == format)
}

@Test(arguments: [
    "http://a.example/s.mp3",
    "http://a.example/pls",
    "http://a.example/x?f=a.pls",
    // HLS is not a list here: the player opens it as it is.
    "http://a.example/live.m3u8",
])
func `names no playlist for other URLs`(link: String) throws {
    #expect(try StreamPlaylists.format(of: url(link)) == nil)
}

@Test
func `names playlists by Content-Type`() {
    #expect(StreamPlaylists.format(contentType: "audio/x-scpls") == .pls)
    #expect(StreamPlaylists.format(contentType: "Audio/X-MpegURL; charset=utf-8") == .m3u)
    #expect(StreamPlaylists.format(contentType: "application/xspf+xml") == .xspf)
    #expect(StreamPlaylists.format(contentType: "video/x-ms-asf") == .asx)
    #expect(StreamPlaylists.format(contentType: "audio/mpeg") == nil)
    #expect(StreamPlaylists.format(contentType: nil) == nil)
}

@Test
func `tells media types from playlist and page types`() {
    #expect(StreamPlaylists.isMediaContentType("audio/mpeg"))
    #expect(StreamPlaylists.isMediaContentType("application/ogg"))
    #expect(StreamPlaylists.isMediaContentType("audio/x-mpegurl") == false)
    #expect(StreamPlaylists.isMediaContentType("video/x-ms-asf") == false)
    #expect(StreamPlaylists.isMediaContentType("text/plain") == false)
    #expect(StreamPlaylists.isMediaContentType(nil) == false)
    #expect(StreamPlaylists.isHTMLContentType("Text/HTML; charset=utf-8"))
}

/// The extension's `shouldInspectStream`: audio files go straight to the
/// player; anything else not named as a playlist or HLS may be one.
@Test(arguments: [
    ("https://a.example/live.mp3", false),
    ("https://a.example/live.AAC?x=1", false),
    ("https://a.example/live.ogg", false),
    ("https://a.example/listen.pls", false),
    ("https://a.example/live.m3u8", false),
    ("https://a.example/listen", true),
    ("https://a.example/;stream.nsv", true),
    ("https://a.example/", true),
])
func `checks only unnamed URLs for being a playlist`(link: String, mayBePlaylist: Bool) throws {
    #expect(try StreamPlaylists.mayBeUnnamedPlaylist(url(link)) == mayBePlaylist)
}

@Test
func `reads the format from the body, not the name`() {
    #expect(PlaylistParsers.sniffFormat("[playlist]\nFile1=x") == .pls)
    #expect(PlaylistParsers.sniffFormat("\u{FEFF}  #EXTM3U\n") == .m3u)
    #expect(PlaylistParsers.sniffFormat("<asx version=\"3.0\">") == .asx)
    #expect(PlaylistParsers.sniffFormat("<?xml?><playlist>") == .xspf)
    #expect(PlaylistParsers.sniffFormat("File1=http://x") == .pls)
    #expect(PlaylistParsers.sniffFormat("\u{FEFF}File1=http://x") == .pls)
    #expect(PlaylistParsers.sniffFormat("http://x") == .m3u)
}

// MARK: - PLS

@Test
func `reads a SomaFM playlist in order`() throws {
    #expect(try PlaylistParsers.parsePLS(playlistFixture("somafm-groovesalad.pls")) == [
        "https://ice1.somafm.com/groovesalad-128-mp3",
        "https://ice2.somafm.com/groovesalad-128-mp3",
        "https://ice4.somafm.com/groovesalad-128-mp3",
        "https://ice5.somafm.com/groovesalad-128-mp3",
        "https://ice6.somafm.com/groovesalad-128-mp3",
    ])
}

@Test
func `reads mixed-case keys, CRLF, and out-of-order numbers`() throws {
    #expect(try PlaylistParsers.parsePLS(playlistFixture("shoutcast-tunein.pls")) == [
        "http://203.0.113.10:8000/;stream.nsv",
        "http://203.0.113.20:8010/stream",
        "http://203.0.113.30:8000/",
    ])
}

@Test
func `ignores titles, lengths and blank entries`() {
    #expect(PlaylistParsers.parsePLS("[playlist]\nTitle1=http://not.example/\nFile1=\nFile2= x ") == ["x"])
}

@Test
func `reads PLS entries only from the playlist section`() throws {
    let text = """
    [metadata]
    File1=https://radio.example/preview
      [Playlist]
    File3=https://radio.example/backup
    File2=https://radio.example/live
    [archive]
    File4=https://radio.example/old
    """
    #expect(try entries(text) == ["https://radio.example/live", "https://radio.example/backup"])
}

@Test
func `keeps supporting headerless PLS entries`() throws {
    #expect(try entries("File2=https://radio.example/backup\nFile1=https://radio.example/live") == [
        "https://radio.example/live",
        "https://radio.example/backup",
    ])
}

// MARK: - M3U

@Test
func `reads a one-line playlist`() throws {
    #expect(try PlaylistParsers.parseM3U(playlistFixture("radiofeeds.m3u")) == [
        "http://stream.live.vc.bbcmedia.co.uk/bbc_radio_fourfm",
    ])
}

@Test
func `reads extended M3U with a BOM, CRLF and comments`() throws {
    #expect(try PlaylistParsers.parseM3U(playlistFixture("extended.m3u")) == [
        "https://stream.radio.example.net/examplefm.aac",
        "http://backup.radio.example.net:8000/examplefm",
        "mms://legacy.radio.example.net/examplefm",
    ])
}

@Test
func `tells real HLS from a plain M3U saved as m3u8`() throws {
    #expect(try PlaylistParsers.isHLS(playlistFixture("bbc-hls-master.m3u8")))
    #expect(try PlaylistParsers.isHLS(playlistFixture("icecast-mount.m3u8")) == false)
    #expect(try PlaylistParsers.isHLS(playlistFixture("extended.m3u")) == false)
    #expect(PlaylistParsers.isHLS("#EXTM3U\r\n  #ext-x-version:3\r\n"))
    #expect(PlaylistParsers.isHLS("\u{FEFF}#EXT-X-STREAM-INF:BANDWIDTH=1\nlow.m3u8"))
}

@Test
func `reads a plain M3U named m3u8`() throws {
    #expect(try entries(playlistFixture("icecast-mount.m3u8")).isEmpty == false)
}

// MARK: - XSPF

@Test
func `reads an Icecast mount's tracks, not the playlist's own location`() throws {
    #expect(try PlaylistParsers.parseXSPF(playlistFixture("icecast-mount.xspf")) == [
        "http://icecast.example.org:8000/jazz-cafe.ogg?type=live&quality=high",
        "https://cdn.example.org/jazz-cafe.mp3?a=1&b=2",
    ])
}

@Test
func `expands no DTD entity`() throws {
    let text = try playlistFixture("xxe.xspf")
    #expect(PlaylistParsers.parseXSPF(text) == [
        "&xxe;",
        "&lol2;",
        "file:///etc/passwd",
        "https://safe.example.org/live.mp3",
    ])
    #expect(try entries(text, base: "https://pl.example/x.xspf") == ["https://safe.example.org/live.mp3"])
}

@Test
func `decodes only predefined and numeric entities`() {
    #expect(PlaylistParsers.decodeXMLText("a&amp;b&#233;&#x41;&lt;&nbsp;&#0;&#xD800;") == "a&béA<&nbsp;&#0;&#xD800;")
    #expect(PlaylistParsers.decodeXMLText("&#x1F4FB;&#99999999;") == "📻&#99999999;")
    #expect(PlaylistParsers.decodeXMLText("&AMP;&#X41;&#x110000;&;&ab") == "&A&#x110000;&;&ab")
}

@Test
func `stops at an unclosed location`() {
    #expect(PlaylistParsers.parseXSPF("<trackList><location>http://a.example/1</location><location>x") == [
        "http://a.example/1",
    ])
}

@Test
func `self-closing trackList ignores playlist-level location and CDATA entries are trimmed`() {
    let emptyTrackList = """
    <?xml version="1.0" encoding="UTF-8"?>
    <playlist version="1" xmlns="http://xspf.org/ns/0/">
      <location>https://example.org/playlist.xspf</location>
      <trackList/>
    </playlist>
    """
    #expect(PlaylistParsers.parseXSPF(emptyTrackList).isEmpty)

    let paddedCDATA = """
    <playlist version="1">
      <trackList>
        <track><location><![CDATA[  https://stream.example.org/live.mp3  ]]></location></track>
        <track><location><![CDATA[   ]]></location></track>
      </trackList>
    </playlist>
    """
    #expect(PlaylistParsers.parseXSPF(paddedCDATA) == [
        "https://stream.example.org/live.mp3",
    ])
}

// MARK: - ASX

@Test
func `reads REF and ENTRYREF in any case, skipping comments`() throws {
    #expect(try PlaylistParsers.parseASX(playlistFixture("windows-media.asx")) == [
        "mms://wm.example.com/classical",
        "http://wm.example.com/classical?MSWMExt=.asf&id=7",
        "http://wm2.example.com/classical",
        "http://wm.example.com/more.asx",
    ])
}

@Test
func `reads ASX tags as the extension's expression does`() {
    // A tag start inside a matched tag is not a tag; a tag whose attributes
    // run past 2000 characters is skipped, and the next one is still read.
    let nested = "<ref href=\"https://outer.example/y\" title=\"<ref href=https://inner.example/x\">"
    #expect(PlaylistParsers.parseASX(nested) == ["https://outer.example/y"])
    let long = "<ref href=\"https://a.example/1\" " + String(repeating: "x", count: 2100) + ">"
        + "<REF HREF=https://b.example/2>"
    #expect(PlaylistParsers.parseASX(long) == ["https://b.example/2"])
    #expect(PlaylistParsers.parseASX("<ref href=\"https://a.example/unclosed\"").isEmpty)
}

@Test
func `keeps only http(s) entries`() throws {
    #expect(try entries(playlistFixture("windows-media.asx"), base: "http://wm.example.com/x.asx") == [
        "http://wm.example.com/classical?MSWMExt=.asf&id=7",
        "http://wm2.example.com/classical",
        "http://wm.example.com/more.asx",
    ])
}

// MARK: - Entries

@Test(arguments: [
    "file:///etc/passwd",
    "data:audio/mpeg;base64,AAAA",
    "javascript:alert(1)",
    "JaVaScRiPt:alert(1)",
    "http://user:pw@a.example/s",
    "http://user@a.example/s",
    "mms://a.example/s",
    "rtsp://a.example/s",
    "content://media/s",
    "http://",
    "http:/live.mp3",
    "http:live.mp3",
])
func `applies the stream URL rules`(refused: String) {
    #expect(entryURL(refused) == nil)
}

@Test
func `accepts an absolute http(s) entry`() {
    #expect(entryURL("https://a.example/s") == "https://a.example/s")
    #expect(entryURL("  http://a.example:8000/;stream.mp3\t") == "http://a.example:8000/;stream.mp3")
}

@Test
func `resolves relative paths against the playlist only when they look like paths`() {
    #expect(entryURL("stream.mp3") == "https://radio.example/playlists/stream.mp3")
    #expect(entryURL("/live") == "https://radio.example/live")
    #expect(entryURL("../up") == "https://radio.example/up")
    #expect(entryURL("//cdn.example/live") == "https://cdn.example/live")
    for refused in ["&xxe;", "File1=http://a.example/", "<html>", "two words", "?q=1", "a b", "error"] {
        #expect(entryURL(refused) == nil, "\(refused)")
    }
    // With no playlist URL there is nothing to resolve against.
    #expect(StreamPlaylists.entryURL("stream.mp3", base: nil) == nil)
}

@Test
func `refuses overlong entries`() {
    let long = "https://a.example/" + String(repeating: "a", count: StreamPlaylists.maximumEntryLength)
    #expect(entryURL(long) == nil)
}

@Test
func `drops duplicates and refuses HLS bodies`() throws {
    #expect(try entries("http://a.example/1\nhttp://a.example/1\nhttp://a.example/2") == [
        "http://a.example/1",
        "http://a.example/2",
    ])
    let hls = try StreamPlaylists.entries(in: playlistFixture("bbc-hls-master.m3u8"), base: base)
    #expect(hls == PlaylistEntries(isHLS: true, urls: []))
}

@Test
func `keeps at most a hundred entries from one body`() throws {
    let body = (1 ... 500).map { "https://a.example/\($0)" }.joined(separator: "\n")
    #expect(try entries(body).count == StreamPlaylists.maximumParsedEntries)
}

@Test
func `an HTML error page yields nothing`() throws {
    #expect(try entries("<html><body>404 Not Found</body></html>").isEmpty)
    #expect(try entries("<!DOCTYPE html>\n<html>\n<body>Not found</body>\n</html>\nerror\n").isEmpty)
}

// MARK: - Hosts (shoutkit-android#391)

@Test(arguments: [
    "https://xn--/live.mp3",
    "https://xn--a.example/live.mp3",
    "http://radio.xn--/stream",
])
func `refuses a host whose punycode does not decode`(entry: String) throws {
    #expect(entryURL(entry) == nil)
    #expect(try StreamPlaylists.isPlayableStreamURL(url(entry)) == false)
    // The add-station field already refused it.
    #expect(throws: CustomStation.InputError.invalidURL) { try CustomStation.streamURL(from: entry) }
}

/// Found by the `url-rules` fuzz target: IDNA maps these to `/`, `@` and
/// `a/c`. Foundation on Linux reads them, and the URL's own text then names
/// another host than it reports; Foundation on macOS does not read them.
@Test(arguments: [
    "https://radio\u{FF0F}example/live",
    "https://user\u{FF20}radio.example/live",
    "https://radio\u{2100}example/live",
    "https://radio%40.example/live",
])
func `refuses a host that maps into a URL delimiter`(entry: String) {
    #expect(entryURL(entry) == nil)
    #expect(URL(string: entry).map(StreamPlaylists.isPlayableStreamURL) != true)
    #expect(throws: CustomStation.InputError.invalidURL) { try CustomStation.streamURL(from: entry) }
}

/// From `url-rules`: decoded, credentials that are not UTF-8 read as `nil`.
@Test(arguments: [
    "https://user:pw%90@ice.example/live",
    "https://us%90er@ice.example/live",
])
func `refuses credentials that do not decode`(entry: String) throws {
    #expect(entryURL(entry) == nil)
    #expect(try StreamPlaylists.isPlayableStreamURL(url(entry)) == false)
}

/// Also from `url-rules`: the field wrote this as `http://xn--i%6b-qwc`,
/// which a backup refused.
@Test
func `refuses a percent escape in a host name, but not in an IPv6 zone`() {
    #expect(entryURL("http://\u{130}%6B/live") == nil)
    #expect(throws: CustomStation.InputError.invalidURL) { try CustomStation.streamURL(from: "http://\u{130}%6B/live") }
    #expect(entryURL("http://[fe80::1%25en0]:8000/live") != nil)
}

@Test(arguments: [
    "https://xn--bcher-kva.example/live.mp3",
    "https://XN--BCHER-KVA.example/live.mp3",
    "http://[2001:db8::1]:8000/live",
    "http://[fe80::1%25en0]:8000/live",
])
func `keeps punycode that decodes and IPv6 hosts`(entry: String) throws {
    #expect(entryURL(entry) == entry)
    #expect(try CustomStation.streamURL(from: entry) == url(entry))
}
