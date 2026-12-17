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

/// The same address through every way it can reach the app: a playlist
/// entry, the "Add station by URL" field, a favorites backup and a log line.
///
/// The rules are written separately in each place, and shoutkit-android#391
/// was a URL one of its rules accepted and the next one refused. A stream a
/// playlist hands the player has to survive the listener saving it, backing
/// it up and adding it by hand, and be named in a log line by its host.
let urlRulesTarget = FuzzTarget(
    name: "url-rules",
    summary: "A playable playlist entry is accepted the same by custom stations, backups and log labels",
) { input in
    for text in input.restLines {
        // The field and the backup trim and refuse padding in their own ways;
        // compare what both see the same.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { continue }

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
