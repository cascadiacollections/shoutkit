import Foundation

/// A playlist body reduced to what may be played.
struct PlaylistEntries: Equatable {
    /// The body is an HLS playlist: its URL is a stream, not a list.
    var isHLS: Bool
    /// Absolute http(s) URLs without credentials, in playlist order, deduplicated.
    var urls: [URL]
}

/// Decides what in a station playlist may be played. Ported from the browser
/// extension's `playlist.ts` (shoutkit-browser-extension#287) and
/// shoutkit-android#383 so all three clients accept and refuse the same
/// entries; the body formats themselves are ``PlaylistParsers``.
///
/// Every body is treated as hostile. The format is read from the body, not
/// the name, because servers mislabel playlists (a bare URL list at
/// `listen.pls`). Every entry must be an http(s) URL with a host and no
/// credentials; relative entries resolve against the playlist's own URL, but
/// only when they look like a path.
public enum StreamPlaylists {
    /// Largest playlist body read. Real ones are a few hundred bytes.
    public static let maximumBytes = 64 * 1024

    /// Entries kept from one body; the rest are never looked at.
    static let maximumParsedEntries = 100

    /// Longest entry, before and after resolving, in UTF-16 code units as the
    /// extension counts them.
    static let maximumEntryLength = 2000

    private static let extensions: [String: PlaylistFormat] = [
        "pls": .pls, "m3u": .m3u, "xspf": .xspf, "asx": .asx, "wax": .asx, "wvx": .asx,
    ]

    private static let contentTypes: [String: PlaylistFormat] = [
        "audio/x-scpls": .pls,
        "audio/scpls": .pls,
        "application/pls+xml": .pls,
        "audio/x-mpegurl": .m3u,
        "audio/mpegurl": .m3u,
        "application/x-mpegurl": .m3u,
        "application/vnd.apple.mpegurl": .m3u,
        "application/xspf+xml": .xspf,
        "video/x-ms-asf": .asx,
        "video/x-ms-asx": .asx,
        "audio/x-ms-asx": .asx,
        "audio/x-ms-wax": .asx,
        "video/x-ms-wvx": .asx,
    ]

    /// Audio files named by extension, as the extension lists them. A station
    /// URL ending in one is never checked for being an unnamed playlist.
    private static let audioExtensions: Set<String> = [
        "aac", "aacp", "flac", "m4a", "mp3", "mp4", "oga", "ogg", "opus", "wav", "weba", "webm",
    ]

    /// The playlist format `url`'s file extension names, ignoring query,
    /// fragment and case. `.m3u8` is HLS, which plays directly, so it names none.
    public static func format(of url: URL) -> PlaylistFormat? {
        extensions[pathExtension(of: url)]
    }

    /// Whether `url` names neither a playlist, HLS, nor an audio file by its
    /// extension, so it could be a playlist served under a plain name
    /// (`/listen` sent as `audio/x-scpls`).
    public static func mayBeUnnamedPlaylist(_ url: URL) -> Bool {
        let pathExtension = pathExtension(of: url)
        return extensions[pathExtension] == nil
            && pathExtension != "m3u8"
            && audioExtensions.contains(pathExtension) == false
    }

    /// The playlist format a Content-Type header names, ignoring parameters and case.
    static func format(contentType: String?) -> PlaylistFormat? {
        mediaType(of: contentType).flatMap { contentTypes[$0] }
    }

    /// Audio or video that is not a playlist type: the server is sending the
    /// stream itself. `application/ogg` counts, as Icecast serves Ogg under it.
    static func isMediaContentType(_ contentType: String?) -> Bool {
        guard let type = mediaType(of: contentType), contentTypes[type] == nil else { return false }
        return type.hasPrefix("audio/") || type.hasPrefix("video/") || type == "application/ogg"
    }

    /// `text/html`: a login or error page where the playlist should have been.
    static func isHTMLContentType(_ contentType: String?) -> Bool {
        mediaType(of: contentType) == "text/html"
    }

    /// Whether `url` may be handed to the player: http(s), a host, and no credentials.
    ///
    /// The credentials are read percent-encoded: decoded, a user or password
    /// that is not UTF-8 once decoded (`user:pw%90@host`) reads as `nil`, and
    /// passed for none (found by the `url-rules` fuzz target).
    public static func isPlayableStreamURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return hasHost(url) && (url.user(percentEncoded: true) ?? "").isEmpty
            && (url.password(percentEncoded: true) ?? "").isEmpty
    }

    /// Whether `url` names a host that both `URL` and `URLComponents` read.
    ///
    /// They disagree on a punycode label that does not decode (`xn--`,
    /// `xn--a.example`): `URL` keeps it as written, `URLComponents` has no
    /// host, and the add-station field (``CustomStation``) refuses it. So a
    /// playlist entry or a backed-up favorite on such a host could not be
    /// added by hand. shoutkit-android#391 drops the same entries, because
    /// OkHttp refuses them too.
    ///
    /// It also refuses a host that IDNA maps into a URL delimiter: U+FF0F
    /// becomes `/`, so `https://radio／example/` reports the host
    /// `radio/example` and is written `https://radio/example/`, whose host is
    /// `radio`. Android and browsers refuse those. A percent escape in a
    /// host name (`%40`, or one IDNA folds into punycode) is refused for the
    /// same reason; only an IPv6 zone (`%25en0`) may have one.
    public static func hasHost(_ url: URL) -> Bool {
        guard url.host()?.isEmpty == false,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              components.host?.isEmpty == false,
              let encodedHost = components.encodedHost
        else {
            return false
        }
        let isIPLiteral = encodedHost.hasPrefix("[")
        guard isIPLiteral || encodedHost.contains("%") == false else { return false }
        let host = url.host(percentEncoded: false) ?? ""
        return host.unicodeScalars.contains { scalar in
            "/?#@\\".unicodeScalars.contains(scalar) || (scalar == ":" && isIPLiteral == false)
        } == false
    }

    /// `text` as a URL a station may keep, or `nil`: one of `schemes`, a
    /// host (``hasHost(_:)``), and text that both `URL` and `URLComponents`
    /// read, exactly as written.
    ///
    /// This is the rule a favorites backup applies on import, so it is also
    /// the rule for every other place a station's address arrives from
    /// outside: a Radio-Browser record and a `holmdel://` link. A directory
    /// station that broke it could be played and saved as a favorite, and
    /// then its backup did not restore. Credentials are allowed here, as the
    /// add-station field allows them; a playlist entry may not carry them
    /// (``isPlayableStreamURL(_:)``).
    public static func stationURL(
        from text: String,
        allowing schemes: Set<String> = ["http", "https"],
    ) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              schemes.contains(scheme), URLComponents(string: text) != nil, hasHost(url)
        else {
            return nil
        }
        return url
    }

    /// One entry as an absolute stream URL, or `nil`.
    ///
    /// Relative entries resolve against `base`, the playlist's own URL after
    /// redirects, but only when they look like a path: an HTML error page or a
    /// stray `key=value` line read as M3U would otherwise become a URL on the
    /// playlist's host (`&xxe;`, `File1=http://…`, `Title=…`). Unlike the
    /// extension and Android, a bare word with no `/` or `.` (`error`, the
    /// last line of an error page) is not a path either; this client already
    /// refused those before it read every format.
    static func entryURL(_ raw: String, base: URL?) -> URL? {
        let text = PlaylistText(raw)
        let value = text.string(text.trimmed(0 ..< text.count))
        guard value.isEmpty == false, value.utf16.count <= maximumEntryLength, isSafe(value) else { return nil }
        let url: URL? = if hasScheme(value) {
            URL(string: value)
        } else if let base, looksLikePath(value) {
            URL(string: value, relativeTo: base)?.absoluteURL
        } else {
            nil
        }
        // The host is asked of this first reading too: one that IDNA maps
        // into a delimiter reads back as a different, valid host.
        guard let absolute = url.flatMap({ hasHost($0) ? $0.absoluteString : nil }) else { return nil }
        // Read back from its own text, so what is returned is what a later
        // `URL(string:)` (a saved favorite, a deep link) will see.
        guard absolute.utf16.count <= maximumEntryLength, isSafe(absolute),
              let resolved = URL(string: absolute), isPlayableStreamURL(resolved)
        else {
            return nil
        }
        return resolved
    }

    /// Parses `text` and keeps only entries that may be played, resolved against `base`.
    static func entries(in text: String, base: URL?) -> PlaylistEntries {
        let format = PlaylistParsers.sniffFormat(text)
        if format == .m3u, PlaylistParsers.isHLS(text) {
            return PlaylistEntries(isHLS: true, urls: [])
        }
        var urls: [URL] = []
        var seen: Set<String> = []
        for raw in PlaylistParsers.parse(text, as: format) {
            guard urls.count < maximumParsedEntries else { break }
            if let url = entryURL(raw, base: base), seen.insert(url.absoluteString).inserted {
                urls.append(url)
            }
        }
        return PlaylistEntries(isHLS: false, urls: urls)
    }

    /// How a stream URL has to be handled before the player can be given it.
    enum Kind: Equatable {
        /// A progressive stream, or a file, the player opens as it is.
        case direct
        /// An HLS playlist, which the player also opens as it is.
        case hls
        /// A playlist whose entries name the real stream.
        case playlist
    }

    static func kind(of url: URL) -> Kind {
        if format(of: url) != nil {
            return .playlist
        }
        return pathExtension(of: url) == "m3u8" ? .hls : .direct
    }

    /// `url` without its fragment, so `list.pls` and `list.pls#again` are the same playlist.
    static func key(of url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url.absoluteString }
        components.fragment = nil
        return components.string ?? url.absoluteString
    }

    /// The lowercased extension of the last path segment, or "".
    private static func pathExtension(of url: URL) -> String {
        let path = url.path(percentEncoded: true)
        let name = path.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        guard let dot = name.lastIndex(of: ".") else { return "" }
        return name[name.index(after: dot)...].lowercased()
    }

    private static func mediaType(of contentType: String?) -> String? {
        guard let contentType else { return nil }
        let type = contentType.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let trimmed = type.trimmingCharacters(in: .whitespaces).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    /// No white space, and none of `<>"'` or backtick or backslash.
    private static func isSafe(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { scalar in
            PlaylistText.isSpace(scalar) == false && "<>\"'`\\".unicodeScalars.contains(scalar) == false
        }
    }

    /// `^[a-z][a-z0-9+.-]*:`, ignoring case.
    private static func hasScheme(_ value: String) -> Bool {
        guard let colon = value.firstIndex(of: ":") else { return false }
        let scheme = value[..<colon].unicodeScalars
        guard let first = scheme.first, first.isASCIILetter else { return false }
        return scheme.allSatisfy { $0.isASCIILetter || ("0" ... "9").contains($0) || "+.-".unicodeScalars.contains($0) }
    }

    /// `^(?:/|\.{1,2}/|[A-Za-z0-9_~-])`, no `://`, no `=` before any of `/?#`,
    /// and a `/` or `.` somewhere.
    private static func looksLikePath(_ value: String) -> Bool {
        guard let first = value.unicodeScalars.first else { return false }
        let startsLikePath = first == "/" || value.hasPrefix("./") || value.hasPrefix("../")
            || first.isASCIILetter || ("0" ... "9").contains(first) || "_~-".unicodeScalars.contains(first)
        let keyEnd = value.firstIndex { "/?#".contains($0) } ?? value.endIndex
        return startsLikePath && value.contains("://") == false && value[..<keyEnd].contains("=") == false
            && (value.contains("/") || value.contains("."))
    }
}

private extension Unicode.Scalar {
    var isASCIILetter: Bool {
        ("a" ... "z").contains(self) || ("A" ... "Z").contains(self)
    }
}
