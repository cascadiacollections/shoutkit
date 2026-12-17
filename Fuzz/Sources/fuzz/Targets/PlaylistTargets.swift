import Foundation
@testable import RadioDirectory

/// What every URL a playlist hands the player must satisfy: http(s), a host,
/// no credentials, no white space or markup, and the same text when read back.
private func requirePlayable(_ url: URL, from body: String, line: UInt = #line) {
    let text = url.absoluteString
    require(isWebScheme(url), "scheme of \(quoted(text)) from \(quoted(body))", line: line)
    require(hasHost(url), "no host in \(quoted(text)) from \(quoted(body))", line: line)
    require(
        (url.user(percentEncoded: true) ?? "").isEmpty && (url.password(percentEncoded: true) ?? "").isEmpty,
        "credentials in \(quoted(text))",
        line: line,
    )
    require(text.utf16.count <= StreamPlaylists.maximumEntryLength, "\(text.utf16.count) characters", line: line)
    require(
        text.unicodeScalars.allSatisfy { scalar in
            PlaylistText.isSpace(scalar) == false && "<>\"'`\\".unicodeScalars.contains(scalar) == false
        },
        "unsafe character in \(quoted(text)) from \(quoted(body))",
        line: line,
    )
    // The player, a saved favorite and a deep link all get this text parsed
    // again. shoutkit-android#391: OkHttp printed a non-ASCII host as
    // punycode it then refused, so an entry could not be opened.
    let again = URL(string: text)
    require(
        again.map(StreamPlaylists.isPlayableStreamURL) == true,
        "\(quoted(text)) does not parse again as playable, from \(quoted(body))",
        line: line,
    )
    require(
        again?.absoluteString == text,
        "\(quoted(text)) reads back as \(quoted(again?.absoluteString)), from \(quoted(body))",
        line: line,
    )
}

/// A playlist body in any of the four formats, as a station URL returns it.
let playlistEntriesTarget = FuzzTarget(
    name: "playlist-entries",
    summary: "PLS, M3U, XSPF and ASX bodies give only playable, unique entries; a BOM changes nothing",
) { input in
    let body = input.restText
    for format in PlaylistFormat.allCases {
        for entry in PlaylistParsers.parse(body, as: format) {
            require(entry.isEmpty == false, "empty \(format) entry from \(quoted(body))")
        }
    }
    let base = URL(string: "https://pl.example/dir/list.pls")
    let entries = StreamPlaylists.entries(in: body, base: base)
    require(entries.isHLS == false || entries.urls.isEmpty, "HLS with entries from \(quoted(body))")
    require(entries.urls.count <= StreamPlaylists.maximumParsedEntries, "\(entries.urls.count) entries")
    require(Set(entries.urls.map(\.absoluteString)).count == entries.urls.count, "duplicates from \(quoted(body))")
    for url in entries.urls {
        requirePlayable(url, from: body)
    }
    // A byte-order mark in front changes nothing.
    if body.unicodeScalars.first != PlaylistText.byteOrderMark {
        let marked = StreamPlaylists.entries(in: "\u{FEFF}" + body, base: base)
        require(marked == entries, "a BOM changed the entries of \(quoted(body))")
    }
}

/// Serves the bodies an input describes: one byte picks each URL's answer.
private struct CannedPlaylistNetwork: PlaylistSource {
    let answers: [String: PlaylistResponse]

    func fetch(_ url: URL, timeout _: Duration) async -> PlaylistResponse {
        answers[url.absoluteString] ?? .unreachable
    }
}

/// Nested playlists over a network the input controls.
let playlistResolveTarget = FuzzTarget(
    name: "playlist-resolve",
    summary: "PlaylistResolver stays within its entry and nesting limits and returns only playable streams",
) { input in
    var input = input
    let links = [
        "https://pl.example/top.pls", "https://pl.example/a.m3u", "https://pl.example/b.xspf",
        "https://c.example/c.asx", "https://pl.example/dir/d.pls",
    ]
    var answers: [String: PlaylistResponse] = [:]
    let bodies = input.restText.components(separatedBy: "\u{1E}")
    for (index, link) in links.enumerated() {
        let finalURL = URL(string: links[Int(input.byte()) % links.count]) ?? URL(fileURLWithPath: "/")
        switch input.byte() % 5 {
        case 0: answers[link] = .media
        case 1: answers[link] = .tooLarge
        case 2: answers[link] = .unreachable
        default: answers[link] = .body(index < bodies.count ? bodies[index] : "", finalURL: finalURL)
        }
    }
    let network = CannedPlaylistNetwork(answers: answers)
    let resolution = blocking { () -> PlaylistResolution? in
        try? await PlaylistResolver(source: network).resolve(
            URL(string: links[0]) ?? URL(fileURLWithPath: "/"),
        )
    }
    guard case let .streams(urls) = resolution else { return }
    require((1 ... PlaylistResolver.maximumEntries).contains(urls.count), "\(urls.count) streams")
    for url in urls {
        requirePlayable(url, from: "resolution")
        if StreamPlaylists.kind(of: url) == .playlist {
            require(answers[url.absoluteString] != nil, "unanswered playlist \(quoted(url.absoluteString)) played")
        }
    }
}
