import Foundation

/// Stations the listener adds by pasting a stream URL, rather than finding them
/// in a directory.
///
/// A custom station is an ordinary ``Station`` whose ``Station/preferredStreamURL``
/// is the address the listener gave. Every directory honors that URL before
/// asking its backend (``PreferredRadioDirectory`` wraps them all), so playback
/// needs nothing new, and persisting one as a favorite keeps the URL. The id
/// carries a fixed prefix so it never parses as a Radio-Browser UUID, which keeps
/// play reports from being sent for it.
public enum CustomStation {
    /// Prefix of every custom station's id.
    public static let idPrefix = "custom-"

    /// Why text typed into the "stream URL" field can't be used.
    public enum InputError: Error, Equatable, Sendable {
        /// Nothing but whitespace.
        case empty
        /// A scheme other than http or https, such as `ftp:` or `file:`.
        case unsupportedScheme
        /// Not a URL with a host.
        case invalidURL
    }

    /// Whether `id` names a station added by URL.
    public static func isCustom(_ id: Station.ID) -> Bool {
        id.rawValue.hasPrefix(idPrefix)
    }

    /// A fresh id for a new custom station.
    public static func makeID() -> Station.ID {
        Station.ID(rawValue: idPrefix + UUID().uuidString.lowercased())
    }

    /// Parses what the listener typed into a stream URL.
    ///
    /// Surrounding whitespace is ignored, and an address with no scheme
    /// (`stream.example.com/live`) is read as https, which is what a browser's
    /// address bar would do.
    public static func streamURL(from input: String) throws(InputError) -> URL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { throw .empty }

        // Only a `://` that ends a leading scheme counts. One later in the text
        // (`radio.example.com/listen?ref=https://x.com`) left the address with
        // no scheme at all, and it was refused as invalid.
        let candidate = hasLeadingScheme(trimmed) ? trimmed : "https://" + trimmed
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased()
        else {
            throw .invalidURL
        }
        guard scheme == "http" || scheme == "https" else { throw .unsupportedScheme }
        // Asked of the URL as well as the components: for `[]` the components
        // report a host of `[]`, and the URL they build has none. The rule is
        // the one playlists and backups use, so all three take the same hosts.
        guard components.host?.isEmpty == false, let url = components.url, StreamPlaylists.hasHost(url) else {
            throw .invalidURL
        }
        return url
    }

    /// The station to save for a stream URL.
    ///
    /// - Parameters:
    ///   - name: What the listener called it. When blank, the stream's host
    ///     (without a leading `www.`) is used instead.
    ///   - streamURL: The address to play: a stream, or an https playlist.
    ///   - id: Defaults to a fresh id from ``makeID()``.
    public static func station(
        name: String,
        streamURL: URL,
        id: Station.ID = makeID(),
    ) -> Station {
        let host = displayHost(of: streamURL)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Station(
            id: id,
            name: trimmedName.isEmpty ? host : trimmedName,
            // Shown as the row's subtitle, so the listener can tell where a
            // station they named themselves actually plays from.
            genre: host,
            listenerCount: 0,
            preferredStreamURL: streamURL,
        )
    }

    /// Whether `url` names a playlist (`.pls`, `.m3u`, `.xspf`, `.asx`,
    /// `.wax`, `.wvx`) rather than a stream.
    ///
    /// Station websites often link a playlist file. The audio engine can't
    /// play those; playback reads them first, and the add sheet checks that
    /// one names a stream (``resolveStreamURL(for:transport:timeout:)``).
    /// `.m3u8` is HLS, which plays directly, and is not a playlist here.
    public static func isPlaylistURL(_ url: URL) -> Bool {
        StreamPlaylists.format(of: url) != nil
    }

    /// The address to save for `url`: `url` itself, without a request, when it
    /// is not a playlist; once read, an https playlist itself; and the first
    /// stream inside an http one.
    ///
    /// Playback reads playlists when a station plays (``PlaylistResolver``),
    /// so a playlist link can be saved as given. Its entries can carry a
    /// session token (`?token=`, `?sid=`) that expires, and a favorite saved
    /// as one synced everywhere and then stopped playing. The playlist is
    /// still read here, so one that names no stream is refused while the
    /// listener can correct the address. An http playlist keeps the old rule:
    /// Apple TV and Apple Watch cannot read one (their ATS allows arbitrary
    /// loads for media only), and a synced favorite must play there.
    public static func resolveStreamURL(
        for url: URL,
        transport: any HTTPTransporting,
        timeout: TimeInterval = 10,
    ) async throws(RadioDirectoryError) -> URL {
        guard isPlaylistURL(url) else { return url }

        let data: Data
        do {
            data = try await transport.data(
                for: URLRequest(url: url, timeoutInterval: timeout),
                maximumBodyBytes: StreamPlaylists.maximumBytes,
            )
        } catch {
            throw RadioDirectoryError(wrapping: error)
        }
        // Playlists are short text; decode totally, as the SHOUTcast client does.
        // PlaylistParser rejects anything that names no http(s) stream. A
        // nested playlist is saved as it is; playback follows it.
        // swiftlint:disable:next optional_data_string_conversion
        let playlist = String(decoding: data, as: UTF8.self)
        let first = try PlaylistParser.firstStreamURL(in: playlist, playlistURL: url)
        return url.scheme?.lowercased() == "https" ? url : first
    }

    /// Whether `text` starts with `scheme://`, a scheme being a letter and
    /// then letters, digits, `+`, `-` or `.` (RFC 3986).
    private static func hasLeadingScheme(_ text: String) -> Bool {
        guard let separator = text.range(of: "://") else { return false }
        let scheme = text[..<separator.lowerBound]
        guard let first = scheme.first, first.isASCII, first.isLetter else { return false }
        return scheme.allSatisfy { character in
            character.isASCII && (character.isLetter || character.isNumber || "+-.".contains(character))
        }
    }

    private static func displayHost(of url: URL) -> String {
        let host = url.host() ?? url.absoluteString
        // Not for a host that is nothing but the prefix: `www.` would leave
        // the station with no name at all.
        return host.count > 4 && host.prefix(4).lowercased() == "www." ? String(host.dropFirst(4)) : host
    }
}
