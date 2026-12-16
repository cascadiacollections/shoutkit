import Foundation
@testable import RadioDirectory
import Testing

// Seeded property tests, after shoutkit-android#383's
// `StreamPlaylistsPropertyTest` and the extension's fast-check suite: bodies
// built from every format's tokens and what a hostile server might send, a
// fixed seed per property so a failure replays exactly. `PLAYLIST_RUNS`
// raises the run count (default 500); `PLAYLIST_SEED` picks another seed.

/// SplitMix64: small, fast, and the same sequence on every platform.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

enum PlaylistProperty {
    static let runs = ProcessInfo.processInfo.environment["PLAYLIST_RUNS"].flatMap(Int.init) ?? 500
    static let seed = ProcessInfo.processInfo.environment["PLAYLIST_SEED"].flatMap(UInt64.init) ?? 287

    /// Runs `check` `runs` times on one generator seeded from `seed + salt`.
    static func forAll(salt: UInt64, _ check: (inout SeededGenerator, Int) throws -> Void) rethrows {
        var generator = SeededGenerator(seed: seed &+ salt)
        for run in 0 ..< runs {
            try check(&generator, run)
        }
    }

    static let base = URL(string: "https://pl.example/dir/list.m3u")

    // Pieces of every format, plus what a hostile server might send.
    static let tokens = [
        "[playlist]", "[Playlist]\r\n", "File1=", "FILE2=", "file10=", "Title1=", "#EXTM3U\n", "#EXTINF:-1,",
        "#EXT-X-STREAM-INF:", "<asx>", "<ref href=\"", "<REF HREF=", "<entryref href='", "<playlist>",
        "<trackList>", "<location>", "</location>", "<![CDATA[", "]]>", "<!--", "-->", "&amp;", "&#x", "&#",
        "&xxe;", "\"", "'", ">", "/>", "\n", "\r\n", "\r", " ", "\u{0}", "\u{FEFF}", "http://a.example/s",
        "https://b.example/live.mp3", "https://c.example/next.pls", "http://user:pw@d.example/",
        "file:///etc/passwd", "data:audio/mpeg;base64,AA", "javascript:alert(1)", "mms://e.example/",
        "//f.example/x", "../up", "?q=1", "stream.mp3", "next.pls", "live.m3u8", "\u{2028}", "\u{A0}",
        "http://˚/", "https://[::1]/s", "http://a.example:99999/", "https://é.example/ü",
    ]

    static func hostileBody(_ generator: inout SeededGenerator) -> String {
        switch Int.random(in: 0 ..< 3, using: &generator) {
        case 0:
            return randomString(&generator, length: Int.random(in: 0 ..< 400, using: &generator), unicode: false)
        case 1:
            return randomString(&generator, length: Int.random(in: 0 ..< 200, using: &generator), unicode: true)
        default:
            var text = ""
            for _ in 0 ..< Int.random(in: 0 ..< 120, using: &generator) {
                if Int.random(in: 0 ..< 4, using: &generator) == 0 {
                    text += randomString(&generator, length: Int.random(in: 0 ..< 8, using: &generator), unicode: false)
                } else {
                    text += tokens.randomElement(using: &generator) ?? ""
                }
            }
            return text
        }
    }

    static func randomString(_ generator: inout SeededGenerator, length: Int, unicode: Bool) -> String {
        var scalars = String.UnicodeScalarView()
        for _ in 0 ..< length {
            let value: UInt32 = unicode && Int.random(in: 0 ..< 4, using: &generator) == 0
                ? UInt32.random(in: 0x80 ... 0x10FFFF, using: &generator)
                : UInt32.random(in: 0 ..< 0x80, using: &generator)
            scalars.append(Unicode.Scalar(value) ?? "\u{2028}")
        }
        return String(scalars)
    }

    static func webURL(_ generator: inout SeededGenerator) -> String {
        let labels = (0 ..< Int.random(in: 1 ... 2, using: &generator)).map { _ in label(&generator) }
        let topLevel = ["com", "org", "fm"].randomElement(using: &generator) ?? "fm"
        let host = labels.joined(separator: ".") + "." + topLevel
        let portNumber = Int.random(in: 1 ... 65535, using: &generator)
        let port = Int.random(in: 0 ..< 4, using: &generator) == 0 ? ":\(portNumber)" : ""
        let segments = (0 ..< Int.random(in: 0 ... 3, using: &generator)).map { _ in label(&generator) }
        let path = segments.joined(separator: "/")
        let query = Bool.random(using: &generator)
            ? "?a=\(label(&generator))&b=\(Int.random(in: 0 ..< 100, using: &generator))"
            : ""
        let scheme = Bool.random(using: &generator) ? "http" : "https"
        return "\(scheme)://\(host)\(port)/\(path)\(query)"
    }

    private static func label(_ generator: inout SeededGenerator) -> String {
        let characters = Array("abcdefghijklmnopqrstuvwxyz0123456789-")
        return String((0 ..< Int.random(in: 1 ... 9, using: &generator)).compactMap { _ in
            characters.randomElement(using: &generator)
        })
    }

    static func xml(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// What every URL a playlist hands the player must satisfy.
    static func isSafe(_ url: URL) -> Bool {
        let text = url.absoluteString
        let unsafe = text.unicodeScalars.contains { PlaylistText.isSpace($0) || "<>\"'`\\".unicodeScalars.contains($0) }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "")
            && url.host()?.isEmpty == false
            && (url.user ?? "").isEmpty && (url.password ?? "").isEmpty
            && text.utf16.count <= StreamPlaylists.maximumEntryLength
            && unsafe == false
            && URL(string: text)?.absoluteString == text
    }
}

@Test
func `parsers never trap and return trimmed, non-empty entries`() {
    PlaylistProperty.forAll(salt: 1) { generator, run in
        let text = PlaylistProperty.hostileBody(&generator)
        for format in PlaylistFormat.allCases {
            for entry in PlaylistParsers.parse(text, as: format) {
                #expect(entry.isEmpty == false, "run \(run), \(format) in \(String(reflecting: text))")
            }
        }
        for entry in PlaylistParsers.parsePLS(text) + PlaylistParsers.parseM3U(text) {
            let scalars = PlaylistText(entry)
            let whole = 0 ..< scalars.count
            #expect(scalars.trimmed(whole) == whole, "run \(run): \(String(reflecting: entry))")
        }
    }
}

@Test
func `only playable, credential-free http(s) URLs come out`() {
    PlaylistProperty.forAll(salt: 2) { generator, run in
        let text = PlaylistProperty.hostileBody(&generator)
        let entries = StreamPlaylists.entries(in: text, base: PlaylistProperty.base)
        if entries.isHLS {
            #expect(entries.urls.isEmpty)
        }
        #expect(entries.urls.count <= StreamPlaylists.maximumParsedEntries)
        #expect(Set(entries.urls.map(\.absoluteString)).count == entries.urls.count, "run \(run): duplicates")
        for url in entries.urls {
            #expect(PlaylistProperty.isSafe(url), "run \(run): \(url.absoluteString) from \(String(reflecting: text))")
        }
    }
}

@Test
func `a BOM and CRLF line endings change nothing`() {
    PlaylistProperty.forAll(salt: 3) { generator, run in
        // Short enough that CRLF keeps it inside the 1 KiB the format is sniffed from.
        var text = PlaylistProperty.hostileBody(&generator).replacingOccurrences(of: "\r", with: "")
        while text.unicodeScalars.first == "\u{FEFF}" {
            text.unicodeScalars.removeFirst()
        }
        text = String(String.UnicodeScalarView(text.unicodeScalars.prefix(500)))
        let plain = StreamPlaylists.entries(in: text, base: PlaylistProperty.base)
        #expect(StreamPlaylists.entries(in: "\u{FEFF}" + text, base: PlaylistProperty.base) == plain, "run \(run) BOM")
        let crlf = text.replacingOccurrences(of: "\n", with: "\r\n")
        #expect(StreamPlaylists.entries(in: crlf, base: PlaylistProperty.base) == plain, "run \(run) CRLF")
    }
}

@Test
func `round-trips generated playlists in every format`() {
    PlaylistProperty.forAll(salt: 4) { generator, run in
        let urls = (0 ..< Int.random(in: 1 ... 8, using: &generator)).map { _ in PlaylistProperty.webURL(&generator) }
        let pls = (["[playlist]", "NumberOfEntries=\(urls.count)"] + urls.enumerated().map { "File\($0 + 1)=\($1)" })
            .joined(separator: "\r\n")
        let m3u = (["#EXTM3U"] + urls.flatMap { ["#EXTINF:-1,x", $0] }).joined(separator: "\n")
        let xspf = "<playlist><trackList>"
            + urls.map { "<track><location>\(PlaylistProperty.xml($0))</location></track>" }.joined()
            + "</trackList></playlist>"
        let asx = "<asx>"
            + urls.map { "<entry><ref href=\"\(PlaylistProperty.xml($0))\"/></entry>" }.joined()
            + "</asx>"
        let documents: [(PlaylistFormat, String)] = [(.pls, pls), (.m3u, m3u), (.xspf, xspf), (.asx, asx)]
        var unique: [String] = []
        for url in urls where unique.contains(url) == false {
            unique.append(url)
        }
        for (format, text) in documents {
            #expect(PlaylistParsers.parse(text, as: format) == urls, "run \(run) \(format)")
            #expect(PlaylistParsers.sniffFormat(text) == format, "run \(run) \(format)")
            let parsed = StreamPlaylists.entries(in: text, base: PlaylistProperty.base).urls.map(\.absoluteString)
            #expect(parsed == unique, "run \(run) \(format)")
        }
    }
}

@Test
func `resolution over any network stays within its limits`() async throws {
    let routeURLs = [
        "https://pl.example/top.pls",
        "https://c.example/next.pls",
        "https://pl.example/dir/next.pls",
        "https://pl.example/top.m3u",
        "https://pl.example/dir/list.m3u",
    ]
    var generator = SeededGenerator(seed: PlaylistProperty.seed &+ 5)
    for run in 0 ..< PlaylistProperty.runs {
        var routes: [String: PlaylistResponse] = [:]
        for link in routeURLs where Bool.random(using: &generator) {
            routes[link] = try randomResponse(&generator, for: link, among: routeURLs)
        }
        let network = FakePlaylistNetwork(routes)
        let top = try url(Bool.random(using: &generator) ? routeURLs[0] : routeURLs[3])
        let result = try await PlaylistResolver(source: network, clock: ManualClock()).resolve(top)
        #expect(network.requests.count <= 1 + PlaylistResolver.maximumEntries, "run \(run)")
        guard case let .streams(urls) = result else { continue }
        #expect((1 ... PlaylistResolver.maximumEntries).contains(urls.count), "run \(run)")
        for url in urls {
            #expect(PlaylistProperty.isSafe(url), "run \(run): \(url.absoluteString)")
            // A playlist is only played as one when its server answered it with audio or HLS.
            if StreamPlaylists.kind(of: url) == .playlist {
                #expect(routes[url.absoluteString] != nil, "run \(run): \(url.absoluteString)")
            }
        }
    }
}

private func randomResponse(
    _ generator: inout SeededGenerator,
    for link: String,
    among links: [String],
) throws -> PlaylistResponse {
    switch Int.random(in: 0 ..< 6, using: &generator) {
    case 0: return .media
    case 1: return .tooLarge
    case 2: return .unreachable
    default:
        let finalURL = Bool.random(using: &generator) ? link : links.randomElement(using: &generator) ?? link
        return try .body(PlaylistProperty.hostileBody(&generator), finalURL: url(finalURL))
    }
}
