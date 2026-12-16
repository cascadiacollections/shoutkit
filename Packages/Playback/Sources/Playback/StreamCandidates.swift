import Foundation
import RadioDirectory

/// The streams one station resolved to, tried in order until one plays.
///
/// A playlist usually lists a primary and its mirrors (SomaFM lists five).
/// While nothing has played yet, a failure moves to the next entry without
/// spending the reconnect budget. After the last entry the list rewinds to
/// the first and ``next()`` returns `nil`: the controller then spends one
/// reconnect on the failure, and that reconnect tries the list again from
/// the top. Once an entry has played, the list stays on it, and later drops
/// go to the reconnect budget alone. The same rule as shoutkit-android#383's
/// `StreamCandidates`.
struct StreamCandidates: Equatable {
    /// Never empty.
    let urls: [URL]
    /// Whether the URLs came out of a playlist, rather than being the
    /// station's own URL.
    let isFromPlaylist: Bool
    /// The playlist could not be loaded, so `urls` is the station's own URL
    /// as a stand-in: a reconnect reads the playlist again rather than
    /// reusing this.
    let isProvisional: Bool
    private var index = 0
    private(set) var hasPlayed = false

    /// The station's own URL, needing no playlist.
    init(single url: URL) {
        urls = [url]
        isFromPlaylist = false
        isProvisional = false
    }

    /// Entries read from a playlist; `nil` when there are none.
    init?(playlistEntries urls: [URL]) {
        guard urls.isEmpty == false else { return nil }
        self.urls = urls
        isFromPlaylist = true
        isProvisional = false
    }

    /// What to play for `playlistURL` once it has been read. Anything that
    /// yields no stream falls back to the URL itself: playing it is no worse
    /// than before playlists were read, and the player then says why it can't.
    init(resolving playlistURL: URL, as resolution: PlaylistResolution) {
        if case let .streams(urls) = resolution, let candidates = Self(playlistEntries: urls) {
            self = candidates
            return
        }
        urls = [playlistURL]
        isFromPlaylist = false
        isProvisional = resolution == .failed(.unreachable)
    }

    /// The entry the player should be given.
    var current: URL {
        urls[index]
    }

    /// The current entry is playing: it is the station's stream from now on.
    mutating func markPlayed() {
        hasPlayed = true
    }

    /// The current entry failed. Returns the next entry to try, or `nil`
    /// when there is none: an entry already played, there is only one, or
    /// every entry failed, in which case ``current`` is the first again.
    mutating func next() -> URL? {
        guard hasPlayed == false, urls.count > 1 else { return nil }
        index = (index + 1) % urls.count
        return index == 0 ? nil : current
    }
}
