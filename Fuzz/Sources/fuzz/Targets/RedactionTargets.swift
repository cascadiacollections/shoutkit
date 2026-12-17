import Foundation
@testable import Playback

/// The parts of a URL a log line must never show. Planted with a marker the
/// host is kept free of, so finding the marker in a label is a leak.
private let secretMarker = "zq9secret"

/// Text from the input with the marker's letters removed, so it can never
/// spell the marker by itself.
private func withoutMarker(_ text: String) -> String {
    String(text.unicodeScalars.filter { "zq9secretZQSECRET".unicodeScalars.contains($0) == false }.map(Character.init))
}

/// How a playlist or stream URL is named in a `.public` log line.
let logLabelTarget = FuzzTarget(
    name: "log-label",
    summary: "URL.playbackLogLabel names a host and port, never a path, query, fragment or credentials",
) { input in
    var input = input
    let shape = input.byte()
    let raw = input.restText
    let lines = input.restLines

    // Any text read as a URL, alone and as a relative playlist entry, has
    // a label with no URL syntax in it besides the port's colon.
    let base = URL(string: "https://pl.example/dir/list.pls?token=\(secretMarker)")
    let parsed = [URL(string: raw), base.flatMap { URL(string: raw, relativeTo: $0)?.absoluteURL }]
    for url in parsed.compactMap(\.self) {
        let label = url.playbackLogLabel
        require(label.isEmpty == false, "empty label for \(quoted(url.absoluteString))")
        require(
            label == "(no host)" || label.unicodeScalars.contains { "/?#@ \n\r\t".unicodeScalars.contains($0) } == false,
            "label \(quoted(label)) for \(quoted(url.absoluteString))",
        )
        require(
            label.lowercased().contains(secretMarker) == false,
            "label \(quoted(label)) leaks the base's query for \(quoted(url.absoluteString))",
        )
        // `::1:8000` could be an address and a port or an address alone.
        require(
            url.host()?.contains(":") != true || label.hasPrefix("["),
            "IPv6 label \(quoted(label)) for \(quoted(url.absoluteString))",
        )
    }

    // A URL with a secret in every part but the host and port.
    let host = withoutMarker(lines.first ?? "")
    let port = lines.count > 1 ? withoutMarker(lines[1]) : ""
    let noise = lines.count > 2 ? lines[2] : ""
    // In the user name, text that cannot end the user name: a `/`, `?`, `#`
    // or `@` there would make the planted secret the host.
    let userNoise = String(withoutMarker(noise).unicodeScalars.filter { "/?#@\\".unicodeScalars.contains($0) == false }
        .map(Character.init))
    var text = (shape & 1 == 0 ? "https" : "HTTP") + "://"
    if shape & 2 != 0 {
        text += "user\(secretMarker)\(userNoise)"
        if shape & 4 != 0 {
            text += ":pw\(secretMarker)"
        }
        text += "@"
    }
    text += host
    if shape & 8 != 0 {
        text += ":" + port
    }
    if shape & 16 != 0 {
        text += "/live/\(secretMarker)\(noise)/stream.mp3"
    }
    if shape & 32 != 0 {
        text += "?sid=\(secretMarker)&\(noise)"
    }
    if shape & 64 != 0 {
        text += "#\(secretMarker)\(noise)"
    }
    let candidates = [URL(string: text), URLComponents(string: text)?.url]
    for url in candidates.compactMap(\.self) {
        let label = url.playbackLogLabel
        require(
            label.lowercased().contains(secretMarker) == false,
            "label \(quoted(label)) leaks a secret of \(quoted(url.absoluteString))",
        )
    }
}
