import Foundation
@testable import Persistence
@testable import Playback
@testable import RadioDirectory

/// Whether a favorites backup keeps `text` as a favorite's stream URL.
private func backupKeepsStream(_ text: String) -> Bool {
    let favorite = FavoritesTransferDocument.Favorite(
        id: "a", name: "A", streamURL: text, genre: "", artworkURL: nil, sortIndex: 0,
    )
    return favorite.importable?.streamURL == text
}

/// The stream URL a Radio-Browser record with `text` as its address
/// becomes, read the way a directory response is, or `nil` when the record
/// is dropped. A second, well-formed record shares the page, as it does in a
/// real response: one bad record must not cost the page.
private func directoryKeeps(_ text: String) -> URL?? {
    let records: [[String: String]] = [
        ["stationuuid": "a", "name": "A", "url": text],
        ["stationuuid": "b", "name": "B", "url": "https://stream.example/b"],
    ]
    guard let body = try? JSONEncoder().encode(records),
          let list = try? JSONDecoder().decode(RadioBrowserList<RadioBrowserStation>.self, from: body)
    else {
        return nil
    }
    let stations = list.elements.compactMap(RadioBrowserDirectoryClient.station(from:))
    require(stations.last?.id == "b", "the record \(quoted(text)) cost the rest of the page")
    return .some(stations.first { $0.id == "a" }?.preferredStreamURL)
}

/// The stream URL a `holmdel://` link carrying `text` gives its station.
private func linkKeeps(_ text: String) -> URL? {
    var components = URLComponents()
    components.scheme = StationLink.appScheme
    components.host = "station"
    components.queryItems = [URLQueryItem(name: "id", value: "a"), URLQueryItem(name: "streamURL", value: text)]
    return components.url.flatMap { StationLink(url: $0) }?.station.preferredStreamURL
}

/// A Radio-Browser record and a `holmdel://` link are two more doors: what
/// either keeps, a backup restores and the add-station field takes, and what
/// a backup refuses, both drop. A favorite saved from the directory whose
/// backup does not restore is the bug this checks for.
private func requireDirectoryAndLinkAgree(_ trimmed: String) {
    let backup = backupKeepsStream(trimmed)
    if let kept = directoryKeeps(trimmed) {
        require(
            (kept != nil) == backup,
            "the directory \(kept == nil ? "drops" : "keeps") \(quoted(trimmed)), which a backup "
                + (backup ? "keeps" : "drops"),
        )
        if let kept {
            // A favorite's backup writes the URL's own text, which can
            // differ from the record's (an IDN host is written as punycode).
            require(
                backupKeepsStream(kept.absoluteString),
                "a backup drops \(quoted(kept.absoluteString)), which the directory kept from \(quoted(trimmed))",
            )
            require(
                (try? CustomStation.streamURL(from: kept.absoluteString)) != nil,
                "the add-station field refuses \(quoted(trimmed)), which the directory keeps",
            )
        }
    }

    // A link carries https only, and trims a byte-order mark with white space.
    guard trimmed.lowercased().hasPrefix("https://"),
          trimmed == trimmed.trimmingCharacters(in: .stationTextPadding)
    else {
        return
    }
    let linked = linkKeeps(trimmed)
    require(
        (linked != nil) == backup,
        "a link \(linked == nil ? "drops" : "keeps") \(quoted(trimmed)), which a backup "
            + (backup ? "keeps" : "drops"),
    )
    if let linked {
        require(
            backupKeepsStream(linked.absoluteString),
            "a backup drops \(quoted(linked.absoluteString)), which a link kept from \(quoted(trimmed))",
        )
    }
}

/// The same address through every way it can reach the app: a playlist
/// entry, the "Add station by URL" field, a favorites backup and a log line.
///
/// The rules are written separately in each place, and shoutkit-android#391
/// was a URL one of its rules accepted and the next one refused. A stream a
/// playlist hands the player has to survive the listener saving it, backing
/// it up and adding it by hand, and be named in a log line by its host. A
/// Radio-Browser record and a `holmdel://` link take the backup's rule.
let urlRulesTarget = FuzzTarget(
    name: "url-rules",
    summary: "Playlist entries, custom stations, backups, directory records, links and log labels agree",
) { input in
    for text in input.restLines {
        // The field and the backup trim and refuse padding in their own ways;
        // compare what both see the same.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { continue }
        requireDirectoryAndLinkAgree(trimmed)

        if let entry = StreamPlaylists.entryURL(trimmed, base: nil) {
            let stored = entry.absoluteString
            require(backupKeepsStream(stored), "a backup drops the playlist entry \(quoted(stored))")
            let typed = try? CustomStation.streamURL(from: stored)
            require(
                typed == entry,
                "the add-station field reads the playlist entry \(quoted(stored)) as \(quoted(typed?.absoluteString))",
            )
            let label = entry.playbackLogLabel
            let host = entry.host() ?? ""
            let named = host.contains(":") ? "[\(host)]" : host
            require(
                label == named || label == "\(named):\(entry.port ?? -1)",
                "log label \(quoted(label)) for \(quoted(stored))",
            )
        }

        // What a backup keeps, the add-station field takes; and what the
        // field saves, a backup of it keeps (FavoritesTransferDocument,
        // #329). Not the reverse of the first: the field escapes what `URL`
        // refuses or reads another way (a control character, a second `@`),
        // and a backup stores its text as it is, so it refuses that text.
        let lowered = trimmed.lowercased()
        guard lowered.hasPrefix("http://") || lowered.hasPrefix("https://") else { continue }
        let typed = try? CustomStation.streamURL(from: trimmed)
        if backupKeepsStream(trimmed) {
            require(typed != nil, "a backup keeps \(quoted(trimmed)), which the field refuses")
        }
        if let typed {
            require(
                backupKeepsStream(typed.absoluteString),
                "a backup drops \(quoted(typed.absoluteString)), which the field saved from \(quoted(trimmed))",
            )
        }
    }
}
