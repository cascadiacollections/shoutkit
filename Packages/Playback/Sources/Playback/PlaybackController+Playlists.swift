import Foundation
import os
import RadioDirectory

// Playlist station URLs (`.pls`, `.m3u`, `.xspf`, `.asx`): reading them into
// the streams they list, trying those in order until one plays, and checking
// once whether a URL with no playlist name that failed as unreadable is a
// playlist anyway. The rules are shoutkit-android#383's; the parsing and its
// limits are `PlaylistResolver` in RadioDirectory.

private let logger = Logger(subsystem: "ShoutKit.Playback", category: "Playlists")

extension PlaybackController {
    /// The streams to try for `station`: those a reconnect reuses, or the
    /// directory's stream URL, read as a playlist when its name says it is one.
    func streamCandidates(
        for station: Station,
        isReconnect: Bool,
    ) async throws(RadioDirectoryError) -> StreamCandidates {
        if isReconnect, let cached = streamCandidates, cached.isProvisional == false {
            return cached
        }
        let url = try await directory.streamEndpoint(for: station).url
        guard let playlistResolver, StreamPlaylists.format(of: url) != nil else {
            return StreamCandidates(single: url)
        }
        // A cancelled read is a superseded request; the caller drops it.
        let resolution = (try? await playlistResolver.resolve(url)) ?? .failed(.unreachable)
        logger.debug(
            "Playlist at \(url.playbackLogLabel, privacy: .public): \(resolution.logSummary, privacy: .public)",
        )
        return StreamCandidates(resolving: url, as: resolution)
    }

    /// Before anything of this station has played, a failed stream hands over
    /// to the playlist's next entry without spending the reconnect budget, or,
    /// for a URL with no playlist name that the engine could not read as
    /// audio, to a one-time check of whether it is a playlist. Returns `false`
    /// when neither applies, and the failure goes to the reconnect budget;
    /// after the last entry the list has rewound, so that reconnect tries
    /// every entry again.
    func failOverToNextStream(for station: Station, after error: PlaybackError) -> Bool {
        guard playbackRequested, var candidates = streamCandidates, candidates.hasPlayed == false else { return false }
        let failed = candidates.current
        if let next = candidates.next() {
            streamCandidates = candidates
            logger.notice(
                """
                Stream at \(failed.playbackLogLabel, privacy: .public) failed; \
                trying \(next.playbackLogLabel, privacy: .public)
                """,
            )
            startPlayback(of: station, isReconnect: true)
            return true
        }
        streamCandidates = candidates
        guard shouldCheckForPlaylist(candidates, of: station, after: error), let playlistResolver else { return false }
        checkForPlaylist(at: candidates.current, of: station, after: error, using: playlistResolver)
        return true
    }

    /// A station URL with no playlist name that the engine could not read as
    /// audio (a body it does not recognise) may still be a playlist, such as
    /// `/listen` served as `audio/x-scpls`. The browser extension checks
    /// every such URL before playing; here that costs nothing until the
    /// engine has failed, and then it is checked once per choice.
    private func shouldCheckForPlaylist(
        _ candidates: StreamCandidates,
        of station: Station,
        after error: PlaybackError,
    ) -> Bool {
        guard case .streamFailed = error else { return false }
        return candidates.urls.count == 1
            && candidates.isFromPlaylist == false
            && playlistProbedStationID != station.id
            && StreamPlaylists.mayBeUnnamedPlaylist(candidates.current)
    }

    /// Reads `url` as a playlist. If it lists streams, they are tried as if
    /// the station had named a playlist; otherwise `error` goes to the
    /// reconnect budget as usual. "Reconnecting" shows meanwhile.
    private func checkForPlaylist(
        at url: URL,
        of station: Station,
        after error: PlaybackError,
        using resolver: PlaylistResolver,
    ) {
        playlistProbedStationID = station.id
        isReconnecting = true
        state = .buffering(station)
        resolveTask?.cancel()
        resolveTask = Task { [weak self] in
            let resolution = (try? await resolver.resolve(url)) ?? .notPlaylist
            guard let self, Task.isCancelled == false, self.activeStation?.id == station.id,
                  self.playbackRequested, self.outputStarted == false
            else {
                return
            }
            if case let .streams(urls) = resolution, let candidates = StreamCandidates(playlistEntries: urls) {
                logger.notice(
                    "Stream at \(url.playbackLogLabel, privacy: .public) is a playlist of \(urls.count) streams",
                )
                self.streamCandidates = candidates
                self.startPlayback(of: station, isReconnect: true)
            } else {
                self.settlePlaybackFailure(error, for: station)
            }
        }
    }
}

private extension PlaylistResolution {
    /// The outcome without the URLs it carries, which may hold tokens.
    var logSummary: String {
        switch self {
        case let .streams(urls): "\(urls.count) stream(s)"
        case let .failed(reason): "failed (\(reason))"
        case .notPlaylist: "not a playlist"
        case .hls: "HLS"
        }
    }
}
