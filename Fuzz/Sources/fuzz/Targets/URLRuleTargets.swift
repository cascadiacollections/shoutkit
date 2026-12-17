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

        // A backup keeps a stream URL exactly when the add-station field
        // would take the same text (FavoritesTransferDocument, #329).
        let lowered = trimmed.lowercased()
        guard lowered.hasPrefix("http://") || lowered.hasPrefix("https://") else { continue }
        let typed = try? CustomStation.streamURL(from: trimmed)
        let kept = backupKeepsStream(trimmed)
        require(
            kept == (typed != nil),
            "backup \(kept ? "keeps" : "drops") \(quoted(trimmed)), the field reads \(quoted(typed?.absoluteString))",
        )
    }
}
