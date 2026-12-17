import Foundation
@testable import RadioDirectory

/// `text` as XML character data or a quoted attribute value.
private func xmlEscaped(_ text: String) -> String {
    var output = ""
    for scalar in text.unicodeScalars {
        switch scalar {
        case "&": output += "&amp;"
        case "<": output += "&lt;"
        case ">": output += "&gt;"
        case "\"": output += "&quot;"
        case "'": output += "&apos;"
        default: output.unicodeScalars.append(scalar)
        }
    }
    return output
}

/// A title on one line: every kind of white space a playlist line can end
/// at becomes a plain space.
private func oneLine(_ text: String) -> String {
    String(String.UnicodeScalarView(text.unicodeScalars.map { PlaylistText.isSpace($0) ? " " : $0 }))
}

/// `urls` written as a playlist in `format`, the way a station's server
/// would write one, with `titles` beside them.
func writePlaylist(_ urls: [URL], titles: [String], as format: PlaylistFormat) -> String {
    func title(_ index: Int) -> String {
        titles.isEmpty ? "" : oneLine(titles[index % titles.count])
    }
    let links = urls.map(\.absoluteString)
    switch format {
    case .pls:
        var text = "[playlist]\nNumberOfEntries=\(links.count)\n"
        for (index, link) in links.enumerated() {
            text += "File\(index + 1)=\(link)\nTitle\(index + 1)=\(title(index))\nLength\(index + 1)=-1\n"
        }
        return text + "Version=2\n"
    case .m3u:
        var text = "#EXTM3U\n"
        for (index, link) in links.enumerated() {
            text += "#EXTINF:-1,\(title(index))\n\(link)\n"
        }
        return text
    case .xspf:
        var text = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        text += "<playlist version=\"1\" xmlns=\"http://xspf.org/ns/0/\">"
        text += "<title>\(xmlEscaped(title(0)))</title><location>https://pl.example/self.xspf</location><trackList>"
        for (index, link) in links.enumerated() {
            text += "<track><title>\(xmlEscaped(title(index)))</title><location>\(xmlEscaped(link))</location></track>"
        }
        return text + "</trackList></playlist>\n"
    case .asx:
        var text = "<asx version=\"3.0\"><title>\(xmlEscaped(title(0)))</title>"
        for (index, link) in links.enumerated() {
            text += "<entry><title>\(xmlEscaped(title(index)))</title><ref href=\"\(xmlEscaped(link))\"/></entry>"
        }
        return text + "</asx>\n"
    }
}

/// Parse, write the entries out in every format, and parse again.
let playlistRoundTripTarget = FuzzTarget(
    name: "playlist-roundtrip",
    summary: "The entries of any playlist, written out as PLS, M3U, XSPF or ASX, read back the same",
) { input in
    let body = input.restText
    let base = URL(string: "https://pl.example/dir/list.pls")
    let entries = StreamPlaylists.entries(in: body, base: base)
    // The body's own lines as titles: whatever a server puts beside an entry.
    let titles = input.restLines
    for format in PlaylistFormat.allCases {
        let written = writePlaylist(entries.urls, titles: titles, as: format)
        let again = StreamPlaylists.entries(in: written, base: base)
        // An ASX tag is read only when its attributes fit the extension's
        // window (`maximumASXAttributes`, DECISIONS.md 2026-12-16), which an
        // entry near the 2000-character limit, escaped and quoted, can pass.
        let expected = format != .asx ? entries.urls : entries.urls.filter { url in
            "href=\"\(xmlEscaped(url.absoluteString))\"/".unicodeScalars.count <= PlaylistParsers.maximumASXAttributes
        }
        require(
            again.urls == expected,
            "\(format) wrote \(entries.urls.map(\.absoluteString)) and read back \(again.urls.map(\.absoluteString))"
                + " (from \(quoted(body)))",
        )
        require(PlaylistParsers.sniffFormat(written) == format || entries.urls.isEmpty, "\(format) sniffed as other")
    }
}

/// How long the slowest of the readers took for `text`, in seconds.
private func slowestRead(of text: String) -> Double {
    let clock = ContinuousClock()
    var slowest = Duration.zero
    for format in PlaylistFormat.allCases {
        slowest = max(slowest, clock.measure { _ = PlaylistParsers.parse(text, as: format) })
    }
    slowest = max(slowest, clock.measure { _ = StreamPlaylists.entries(in: text, base: nil) })
    slowest = max(slowest, clock.measure { _ = PlaylistParsers.isHLS(text) })
    let (seconds, attoseconds) = slowest.components
    return Double(seconds) + Double(attoseconds) / 1e18
}

/// The input repeated to the 64 KiB a playlist read keeps, so a pattern that
/// costs more than linear time shows up as time.
let playlistScaleTarget = FuzzTarget(
    name: "playlist-scale",
    summary: "A 64 KiB playlist of any repeated pattern parses in linear time",
) { input in
    let unit = input.restText
    guard unit.isEmpty == false else { return }
    let limit = StreamPlaylists.maximumBytes
    var body = unit
    while body.utf8.count * 2 <= limit {
        body += body
    }
    // The fuzzer's coverage counters slow every branch, and CI runs four
    // targets on a small machine; the package's own test asks for 500 ms
    // without either. A pattern that is quadratic in 64 KiB takes far longer.
    let seconds = slowestRead(of: body)
    require(seconds < 4, "\(seconds) s for \(body.utf8.count) bytes of \(quoted(String(unit.prefix(200))))")
}
