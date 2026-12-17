import Foundation
@testable import RadioDirectory

/// A playlist body, as a station's tune-in URL or a pasted link returns it.
let playlistTarget = FuzzTarget(
    name: "playlist",
    summary: "PlaylistParser returns only http(s) URLs that name a host",
) { input in
    let playlist = input.restText
    let tuneIn = URL(string: "https://yp.shoutcast.com/sbin/tunein-station.pls?id=1")
    for playlistURL in [nil, tuneIn] {
        guard let url = try? PlaylistParser.firstStreamURL(in: playlist, playlistURL: playlistURL) else { continue }
        require(isWebScheme(url), "scheme of \(quoted(url.absoluteString)) from \(quoted(playlist))")
        require(hasHost(url), "no host in \(quoted(url.absoluteString)) from \(quoted(playlist))")
    }
}

/// What a listener types or pastes into "Add station by URL" (the first
/// line), and, when that names a playlist, the body its server sends (the
/// rest). Without the body the target reached only the address rules, and
/// stopped finding anything new a second into a run.
let customStationTarget = FuzzTarget(
    name: "custom-station",
    summary: "CustomStation.streamURL gives a playable, storable URL or refuses; a playlist's stream is playable",
) { input in
    let text = input.restText
    let lineEnd = text.firstIndex(of: "\n") ?? text.endIndex
    let typed = String(text[..<lineEnd])
    let body = lineEnd < text.endIndex ? String(text[text.index(after: lineEnd)...]) : ""
    guard let url = try? CustomStation.streamURL(from: typed) else { return }
    require(isWebScheme(url), "scheme of \(quoted(url.absoluteString)) from \(quoted(typed))")
    require(hasHost(url), "no host in \(quoted(url.absoluteString)) from \(quoted(typed))")

    // The favorite stores the URL as text and reads it back with URL(string:).
    let stored = url.absoluteString
    require(URL(string: stored) != nil, "\(quoted(stored)) does not read back, from \(quoted(typed))")
    // Pasting the saved address again must give the same station.
    let again = try? CustomStation.streamURL(from: stored)
    require(again == url, "\(quoted(stored)) reads as \(quoted(again?.absoluteString)), from \(quoted(typed))")

    let station = CustomStation.station(name: "", streamURL: url, id: "custom-fuzz")
    require(
        station.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
        "blank station name for \(quoted(stored))",
    )
    // Saving a playlist URL reads the playlist for the stream to keep. An
    // https playlist is kept as it is; any other gives its first entry.
    guard CustomStation.isPlaylistURL(url) else { return }
    let transport = CannedTransport(body: Data(body.utf8), contentType: "audio/x-scpls")
    let saved = blocking { try? await CustomStation.resolveStreamURL(for: url, transport: transport, timeout: 1) }
    guard let saved else { return }
    require(
        isWebScheme(saved) && StreamPlaylists.hasHost(saved),
        "saved \(quoted(saved.absoluteString)) for \(quoted(stored))",
    )
    if url.scheme?.lowercased() == "https" {
        require(saved == url, "https playlist \(quoted(stored)) saved as \(quoted(saved.absoluteString))")
    }
}

/// A `holmdel://` link, which any app or web page can open.
let stationLinkTarget = FuzzTarget(
    name: "station-link",
    summary: "StationLink accepts only https, and reads its own links back",
) { input in
    let text = input.restText
    guard let url = URL(string: text), let link = StationLink(url: url) else { return }
    require(link.station.id.rawValue.isEmpty == false, "empty id from \(quoted(text))")
    require(link.station.name.isEmpty == false, "empty name from \(quoted(text))")
    let remotes = [link.station.preferredStreamURL, link.station.artworkURL].compactMap(\.self)
    for remote in remotes {
        require(
            remote.scheme?.lowercased() == "https",
            "\(quoted(remote.absoluteString)) accepted from \(quoted(text))",
        )
    }
    // A URL that does not read back is dropped by the link built from it.
    guard remotes.allSatisfy(readsBack) else { return }
    let again = StationLink(url: link.url())
    require(again == link, "\(quoted(text)) reads back as \(String(describing: again)), not \(link)")
}

/// A station of any shape, sent out through the links and payloads the app
/// builds for widgets, Handoff and the tags column.
let stationEmitTarget = FuzzTarget(
    name: "station-emit",
    summary: "a Station round-trips through StationLink, Handoff and tags CSV",
) { input in
    var input = input
    let flags = input.byte()
    let listenerCount = input.wideInt()
    let bitrate = input.wideInt()
    let votes = input.wideInt()
    var lines = input.restLines[...]
    func nextLine() -> String {
        lines.popFirst() ?? ""
    }
    func optional(_ value: String, when bit: UInt8) -> String? {
        flags & bit == 0 ? nil : value
    }

    let station = Station(
        id: Station.ID(nextLine()),
        name: nextLine(),
        genre: nextLine(),
        // Cut at every comma scalar, so no tag holds one: a tag with a comma
        // in it cannot be told from two tags once stored.
        tags: flags & 1 == 0 ? nil : nextLine().unicodeScalars
            .split(separator: ",", omittingEmptySubsequences: false)
            .map { String(String.UnicodeScalarView($0)) },
        country: optional(nextLine(), when: 2),
        codec: optional(nextLine(), when: 4),
        language: optional(nextLine(), when: 8),
        listenerCount: listenerCount,
        bitrate: flags & 16 == 0 ? nil : bitrate,
        clickTrend: flags & 32 == 0 ? nil : votes &- bitrate,
        votes: flags & 64 == 0 ? nil : votes,
        // Only URLs that read back: a link or a Handoff payload carries a
        // URL as text, so any other kind cannot arrive the same.
        artworkURL: URL(string: nextLine()).flatMap { readsBack($0) ? $0 : nil },
        preferredStreamURL: URL(string: nextLine()).flatMap { readsBack($0) ? $0 : nil },
    )
    let link = StationLink(station: station, autoPlay: flags & 128 != 0, presentNowPlaying: flags & 1 != 0)

    // 1. The deep link. `url()` traps if it cannot build one.
    let url = link.url()
    let id = station.id.rawValue
    if let parsed = StationLink(url: url) {
        // A blank id is replaced by the stream URL, and a padded one is trimmed.
        if id.isEmpty == false, id == id.trimmingCharacters(in: .stationTextPadding) {
            require(parsed.station.id == station.id, "id \(quoted(id)) came back as \(quoted(parsed.station.id.rawValue))")
        }
        for (sent, received) in [
            (station.preferredStreamURL, parsed.station.preferredStreamURL),
            (station.artworkURL, parsed.station.artworkURL),
        ] {
            // A link parses only https URLs a backup would restore.
            guard let sent, StreamPlaylists.stationURL(from: sent.absoluteString, allowing: ["https"]) != nil else {
                require(received == nil, "\(quoted(sent?.absoluteString)) came back as \(quoted(received?.absoluteString))")
                continue
            }
            require(
                received == sent,
                "\(quoted(sent.absoluteString)) came back as \(quoted(received?.absoluteString))",
            )
        }
        require(parsed.autoPlay == link.autoPlay && parsed.presentNowPlaying == link.presentNowPlaying, "flags changed")
    } else {
        require(
            id.trimmingCharacters(in: .stationTextPadding).isEmpty,
            "own link does not parse: \(quoted(url.absoluteString))",
        )
    }

    // 2. Handoff carries the whole station as JSON.
    let handedOff = StationLink(handoffUserInfo: link.handoffUserInfo)
    require(handedOff == link, "Handoff gave \(String(describing: handedOff)), not \(link)")

    // 3. The tags column.
    if let tags = station.tags {
        let kept = tags.map { $0.trimmingCharacters(in: .stationTextPadding) }.filter { $0.isEmpty == false }
        let stored = Station.tags(fromCSV: Station.tagsCSV(from: tags))
        require(stored == (kept.isEmpty ? nil : kept), "tags \(tags) stored as \(String(describing: stored))")
    }
}

/// Free text that reaches the name formatter and the search filters.
let stationTextTarget = FuzzTarget(
    name: "station-text",
    summary: "StationNameFormatter output is tidy; filters and geo take any text",
) { input in
    // Foundation on Linux stops a case-insensitive search at a NUL, or traps
    // in it. Apple's does neither, so that is not this code's to answer for.
    guard input.rest.contains(0) == false else { return }
    let lines = input.restLines
    let text = lines.first ?? ""
    let other = lines.dropFirst().first ?? ""

    let name = StationNameFormatter.normalize(text)
    require(name.contains("_") == false, "underscore left in \(quoted(name))")
    require(
        name.components(separatedBy: .whitespacesAndNewlines).contains("") == false || name.isEmpty,
        "untidy spacing in \(quoted(name)) from \(quoted(text))",
    )

    let filters = StationSearchFilters(bitrateMin: text.count, bitrateMax: other.count, tag: text, countryCode: other)
    let normalized = filters.normalized
    if let low = normalized.bitrateMin, let high = normalized.bitrateMax {
        require(low <= high, "bitrate range \(low)...\(high)")
    }
    let station = Station(id: "fuzz", name: name, genre: other, tags: [text], country: other, listenerCount: 0, bitrate: 128)
    _ = normalized.matches(station)
    _ = normalized.radioBrowserQueryItems()
    if let tag = normalized.tag {
        // A station tagged with exactly the filter's tag always matches it.
        require(StationSearchFilters(tag: tag).matches(station) || text != tag, "tag \(quoted(tag)) does not match itself")
    }
    let geo = RadioBrowserGeoFilter(countryCode: other)
    require(geo.countryCode?.isEmpty != true, "empty country code")
    _ = geo.snapshotIdentity
}
