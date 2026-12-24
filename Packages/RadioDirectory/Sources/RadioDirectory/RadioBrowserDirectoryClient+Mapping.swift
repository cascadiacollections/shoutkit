import Foundation

/// Radio-Browser DTO -> domain `Station` mapping, split out of
/// RadioBrowserDirectoryClient.swift when that file crossed SwiftLint's 400-line
/// `file_length` limit. It is a clean seam rather than an arbitrary cut: purely a
/// translation layer that touches no actor state, performs no I/O, and whose
/// every member is already `static`. Splitting it is also what let the client
/// file drop its blanket `type_body_length` suppression — the house remedy for a
/// long type is a real seam, not a rule opt-out.
///
/// Note for future editors: do not write that opt-out directive literally in
/// prose here. SwiftLint scans every comment for the directive token, so even
/// inside backticks it is parsed as a real command — and the words following it
/// are read as rule names. Doing exactly that is what turned this comment into
/// 11 violations once.
extension RadioBrowserDirectoryClient {
    static func station(from dto: RadioBrowserStation) -> Station? {
        let name = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedName = StationNameFormatter.normalize(name)
        guard normalizedName.isEmpty == false, dto.stationuuid.isEmpty == false else {
            return nil
        }

        // `url_resolved` is the directly playable stream; fall back to `url`.
        // The record is dropped, as a nameless one is, unless that address
        // meets the rule a favorites backup restores by: a station saved
        // from the directory must come back from its own backup.
        let rawStream = [dto.urlResolved, dto.url]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { $0.isEmpty == false }
        guard let rawStream, let streamURL = StreamPlaylists.stationURL(from: rawStream) else {
            return nil
        }

        return Station(
            id: Station.ID(dto.stationuuid),
            name: normalizedName,
            genre: genre(from: dto),
            tags: tags(from: dto),
            country: normalizedValue(dto.country),
            codec: normalizedValue(dto.codec),
            language: normalizedValue(dto.language),
            listenerCount: 0,
            bitrate: (dto.bitrate ?? 0) > 0 ? dto.bitrate : nil,
            clickTrend: dto.clicktrend,
            votes: dto.votes,
            artworkURL: artworkURL(from: dto.favicon),
            preferredStreamURL: streamURL,
        )
    }

    /// The first tag that is a genre (see ``StationGenre``), from the same
    /// split as the tag list. The record's own country and state are passed
    /// along because a tag that repeats one says where the station is:
    /// "california" on a station whose `state` is California. A station with
    /// no genre is captioned with its country, and one with neither is "Radio".
    static func genre(from dto: RadioBrowserStation) -> String {
        let country = dto.country?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let ownPlaces = [country, dto.state ?? ""]
        if let genre = StationGenre.first(in: tags(from: dto), apartFrom: ownPlaces) {
            return genre
        }
        return country.isEmpty ? StationGenre.fallback : country
    }

    static func tags(from dto: RadioBrowserStation) -> [String]? {
        Station.tags(fromCSV: dto.tags)
    }

    static func normalizedValue(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Favicons are frequently plain http://, which ATS blocks for image loads
    /// (the app's ATS exception covers AV media only). Upgrading to https is a
    /// best-effort heuristic — if the host doesn't support it, the artwork
    /// placeholder shows instead.
    ///
    /// Non-web schemes, relative paths, hostless URLs, and hosts a favorites
    /// backup refuses are dropped using ``StreamPlaylists/stationURL(from:allowing:)``
    /// so untrusted directory records cannot point artwork loaders at local or
    /// malformed URLs.
    static func artworkURL(from favicon: String?) -> URL? {
        let trimmed = favicon?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard trimmed.isEmpty == false,
              let url = StreamPlaylists.stationURL(from: trimmed)
        else {
            return nil
        }

        if url.scheme?.caseInsensitiveCompare("http") == .orderedSame {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                return nil
            }
            components.scheme = "https"
            // `http://host:8080` → `https://host` rather than preserving an
            // arbitrary cleartext port that is unlikely to serve TLS.
            components.port = nil
            return components.url.flatMap { StreamPlaylists.stationURL(from: $0.absoluteString, allowing: ["https"]) }
        }

        return url
    }
}
