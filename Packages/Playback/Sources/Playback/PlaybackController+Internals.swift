import Foundation
import RadioDirectory

// Internal wiring for `PlaybackController`: stream start/restart, audio-status
// handling, ICY track-info fan-out, and album-art resolution. Split out of
// PlaybackController.swift so the public state/intents surface stays a short,
// readable file; the timer-driven housekeeping and recovery it schedules lives
// one file further out, in PlaybackController+Recovery.swift. The controller's
// stored properties are `internal` (not `private`) to let these extensions drive
// them; none of that is public API.

// MARK: - Wiring

extension PlaybackController {
    /// Starts (or restarts) the stream for `station` without treating it as a
    /// new listening choice: `onStationPlayed` (recents logging, play
    /// reporting) fires only from ``play(_:trigger:)``, so internal restarts — resume
    /// after the paused-release teardown, retry after a failure — don't
    /// double-log or double-report.
    func startPlayback(of station: Station, isReconnect: Bool = false) {
        resolveTask?.cancel()
        albumArtTask?.cancel()
        albumArtTask = nil
        pausedReleaseTimer.cancel()
        stallCeilingTimer.cancel()
        reconnectTimer.cancel()
        resumeWatchdogTimer.cancel()
        resumeAfterRouteChange = false
        // A station switch must retire the previous output before ownership
        // moves to the new station. Endpoint resolution can take seconds or
        // fail; leaving the old output alive makes pause and failure lie about
        // what the listener can still hear.
        if outputStarted {
            retireActiveStreamGeneration()
            output.stop()
        }
        activeStation = station
        state = .loading(station)
        outputStarted = false
        let streamGeneration = activeStreamGeneration &+ 1
        activeStreamGeneration = streamGeneration
        disarmInterruptionResume()
        // A reconnect keeps the last-known track on screen while it re-buffers
        // (ICY repopulates it on success) and must NOT reset the attempt
        // counter — resetting here would refill the budget every retry and
        // loop forever. A fresh start (`play`, or `resume` restarting a
        // torn-down player) clears both.
        if !isReconnect {
            reconnectAttempts = 0
            nowPlaying = nil
            albumArtURL = nil
            appleMusicURL = nil
            didPublishTrackResources = false
        }

        resolveTask = Task { [weak self] in
            guard let self else { return }
            do {
                // Reconnects reuse what the first attempt resolved rather than
                // re-running resolution each backoff; a fresh `play(_:)` clears
                // the cache so it can't go stale across choices.
                let candidates = try await self.streamCandidates(for: station, isReconnect: isReconnect)
                guard self.isCurrentRequest(for: station) else { return }
                self.streamCandidates = candidates
                self.tapToAudioTrace?.markResolved(url: candidates.current)
                // Claim ownership before entering the engine so a synchronous
                // failure callback can tear it down without this method later
                // overwriting that decision.
                self.outputStarted = true
                self.output.start(url: candidates.current, streamGeneration: streamGeneration)
                guard self.ownsStartedOutput(for: station, generation: streamGeneration) else { return }
                self.tapToAudioTrace?.markOutputStarted()
                // The stall ceiling runs from here: an engine that never reports
                // a status would otherwise hold "Connecting", and a playlist's
                // next entry, for good (shoutkit-browser-extension#290).
                self.scheduleStallCeiling(for: station)
                // Pass the preserved track/art through: on a reconnect the
                // last-known track must stay on the lock screen while the
                // stream re-buffers (both are nil on a fresh start anyway).
                self.pushNowPlaying(for: station, isPlaying: true)
            } catch let error as RadioDirectoryError {
                guard self.isCurrentRequest(for: station) else { return }
                self.handleResolutionFailure(error, for: station)
            } catch {
                guard self.isCurrentRequest(for: station) else { return }
                self.handleResolutionFailure(.transport(error.localizedDescription), for: station)
            }
        }
    }

    private func isCurrentRequest(for station: Station) -> Bool {
        Task.isCancelled == false && activeStation?.id == station.id && playbackRequested
    }

    private func ownsStartedOutput(for station: Station, generation: UInt64) -> Bool {
        outputStarted && activeStation?.id == station.id
            && activeStreamGeneration == generation && playbackRequested
    }

    /// Endpoint resolution fails for the same transient reasons the stream
    /// itself does (tunnel, cell handoff), so retryable failures get the same
    /// bounded reconnect budget instead of surfacing `.failed` at once — which
    /// matters most when the failure happens *during* a scheduled reconnect,
    /// where bailing out would abandon the rest of the budget. `activeStation`
    /// is kept either way so the failed state stays recoverable via
    /// `resume()`/`togglePlayPause()`.
    func handleResolutionFailure(_ error: RadioDirectoryError, for station: Station) {
        guard playbackRequested else { return }
        tapToAudioTrace?.cancel()
        tapToAudioTrace = nil
        let playbackError = PlaybackError.directory(error)
        let fallback = PlaybackState.failed(playbackError)
        if playbackError.isRetryable == false {
            playbackRequested = false
            isReconnecting = false
            state = fallback
            pushNowPlaying(for: station, isPlaying: false)
        } else {
            attemptReconnect(for: station, fallback: fallback)
        }
    }

    /// The ordinary surface push: current track plus whatever artwork has already
    /// resolved for it. Every caller wants this except the track boundary, which
    /// is the one place `.resolving` is the honest answer (see `handleTrackInfo`).
    func pushNowPlaying(for station: Station, isPlaying: Bool) {
        nowPlayingCenter.update(
            station: station,
            track: nowPlaying,
            isPlaying: isPlaying,
            artwork: .resolved(albumArtURL),
        )
    }

    func configureOutput() {
        output.onStatusChange = { [weak self] update in
            self?.handleStatusChange(update)
        }
        output.onTrackInfo = { [weak self] info in
            self?.handleTrackInfo(info)
        }
    }

    var isOutputPlaying: Bool {
        if case .playing = state {
            return true
        }
        return false
    }

    func handleStatusChange(_ update: AudioStatusUpdate) {
        guard let station = activeStation, handleSystemStatusUpdate(update, station: station) == false else { return }
        // Stream-scoped callbacks must carry the generation handed to `start`.
        // Treating nil as a wildcard defeats the stale-callback boundary for
        // third-party AudioOutput implementations that omit the token.
        guard update.streamGeneration == activeStreamGeneration else { return }

        switch update.status {
        case .buffering:
            handleBuffering(for: station)
        case .playing:
            handlePlaying(for: station)
        case .paused:
            handlePaused(for: station)
        case let .failed(playbackError):
            handlePlaybackFailure(playbackError, for: station)
        case .endOfStream:
            guard playbackRequested else { return }
            handleEndOfStream(for: station)
        default:
            break
        }
    }

    private func handleSystemStatusUpdate(_ update: AudioStatusUpdate, station: Station) -> Bool {
        guard update.status.isSystemWide else { return false }
        guard update.streamGeneration == nil else { return true }
        _ = handleSystemStatus(update.status, station: station)
        return true
    }

    private func handleBuffering(for station: Station) {
        guard playbackRequested else { return }
        pausedReleaseTimer.cancel()
        resumeWatchdogTimer.cancel()
        // While connecting, the ceiling armed at start keeps running: re-arming
        // on every report let an engine that repeats `.buffering` dodge it.
        let wasConnecting = isConnecting
        state = .buffering(station)
        if wasConnecting == false {
            scheduleStallCeiling(for: station)
        }
    }

    private func handlePlaying(for station: Station) {
        guard playbackRequested else { return }
        resumeAfterRouteChange = false
        isReconnecting = false
        pausedReleaseTimer.cancel()
        stallCeilingTimer.cancel()
        reconnectTimer.cancel()
        resumeWatchdogTimer.cancel()
        // Not a budget refill: a stream that drops again within
        // `stablePlaybackWindow` keeps spending the same budget.
        timeSincePlaying = stopwatch(on: clock)
        streamCandidates?.markPlayed()
        state = .playing(station)
        tapToAudioTrace?.completeIfNeeded()
        tapToAudioTrace = nil
        pushNowPlaying(for: station, isPlaying: true)
    }

    private func handlePaused(for station: Station) {
        // A delayed acknowledgement of an earlier pause must not override a
        // newer resume/play intent. The controller stays paused while a resume
        // is pending anyway, so only an intent that still asks for silence may
        // drive this transition.
        guard playbackRequested == false else { return }
        stallCeilingTimer.cancel()
        reconnectTimer.cancel()
        tapToAudioTrace?.cancel()
        tapToAudioTrace = nil
        state = .paused(station)
        pushNowPlaying(for: station, isPlaying: false)
        schedulePausedRelease()
    }

    /// Makes a pause visible when a failed/stalled output is already torn down
    /// and therefore cannot acknowledge `output.pause()` itself.
    func pauseTornDownOutputIfNeeded() -> Bool {
        guard outputStarted == false, let station = activeStation else { return false }
        state = .paused(station)
        pushNowPlaying(for: station, isPlaying: false)
        schedulePausedRelease()
        return true
    }

    private func handlePlaybackFailure(_ error: PlaybackError, for station: Station) {
        guard playbackRequested else { return }
        pausedReleaseTimer.cancel()
        stallCeilingTimer.cancel()
        resumeWatchdogTimer.cancel()
        tapToAudioTrace?.cancel()
        tapToAudioTrace = nil
        retireActiveStreamGeneration()
        output.stop()
        outputStarted = false
        if failOverToNextStream(for: station, after: error) {
            return
        }
        settlePlaybackFailure(error, for: station)
    }

    /// Invalidates callbacks from the currently loaded stream before teardown
    /// or a delayed retry creates a replacement generation.
    func retireActiveStreamGeneration() {
        activeStreamGeneration &+= 1
    }

    func handleTrackInfo(_ info: AudioTrackInfo) {
        guard let station = activeStation, outputStarted,
              info.streamGeneration == activeStreamGeneration else { return }

        // Engine metadata callbacks are delivered asynchronously, so an event
        // emitted for the *previous* station can land after a fast station
        // switch has already set `activeStation` to the new one. Legitimate
        // ICY metadata only flows once this station's stream has started;
        // any arriving track info for the old station is dropped by the
        // generation guard above, preventing stale attribution across surfaces.

        // Conservative gate: junk (a URL, the station's own name, promo copy,
        // a bare ID token) never reaches now-playing or history. A track that
        // fails the check is dropped, not blanked — the previous good track
        // (or nothing) stays on screen rather than flashing to empty.
        guard SongTitleFilter.isLikelySongTitle(info, stationName: station.name) else { return }

        // ICY pushes often repeat identical track info (the Live Activity
        // coordinator dedupes for the same reason). Ignore duplicates so the
        // lock screen doesn't flash back to station art and the album art
        // lookup isn't refired for a track already resolved.
        if let current = nowPlaying,
           current.stationID == station.id,
           current.title == info.title,
           current.artist == info.artist {
            // A repeated push is the only retry for a lookup that failed
            // transiently: hits and definitive misses are cached, transient
            // failures are not, and nothing else asks again for this track.
            // The lookup itself may run. Publishing the same answer again
            // must not: each publication writes listening history.
            if albumArtURL == nil, appleMusicURL == nil, albumArtTask == nil {
                resolveTrackResources(for: info)
            }
            return
        }

        // Clear any art/link from a previous track while resolution is in flight.
        // Order matters: observers (including the Live Activity coordinator)
        // must see the stale artwork clear before they see the new metadata, or
        // they can momentarily pair the new title with the previous track's art.
        albumArtURL = nil
        appleMusicURL = nil
        didPublishTrackResources = false
        let metadata = NowPlayingMetadata(
            stationID: station.id,
            title: info.title,
            artist: info.artist,
            receivedAt: Date(),
        )
        nowPlaying = metadata
        onTrackHeard?(HeardTrack(station: station, track: metadata, artworkURL: nil, appleMusicURL: nil))

        // The title has to reach the system surface now — it's what a listener
        // (and a head unit) sees change at the track boundary. The artwork answer
        // is a lookup away, so say so rather than pushing the station favicon as
        // if it were this track's art: on Bluetooth that would be two artwork
        // changes per song, and the car loses that race. `resolveTrackResources`
        // always pushes the verdict, including a miss, so the hold is bounded.
        let artwork: NowPlayingArtwork = trackResourcesProvider == nil ? .resolved(nil) : .resolving
        nowPlayingCenter.update(
            station: station,
            track: metadata,
            isPlaying: isOutputPlaying,
            artwork: artwork,
        )

        resolveTrackResources(for: info)
    }

    /// Best-effort resource resolution: resolve album art and the Apple Music
    /// link asynchronously, publish both, and re-push the now-playing surface
    /// with the resolved artwork (the lock screen has no link affordance).
    func resolveTrackResources(for info: AudioTrackInfo) {
        guard let provider = trackResourcesProvider else { return }
        albumArtTask?.cancel()
        albumArtTask = Task { [weak self] in
            let resources = await provider(info)
            guard Task.isCancelled == false, let self else { return }
            // Only apply if the track hasn't changed while we awaited.
            guard self.nowPlaying?.title == info.title,
                  self.nowPlaying?.artist == info.artist else { return }
            // Resolution for the current track is complete; clearing the
            // handle is what re-arms this method's duplicate-push retry.
            // (A superseded task returns above and leaves
            // the handle owned by its replacement.)
            self.albumArtTask = nil
            // The first answer publishes even when both URLs are nil. That
            // `.resolved` push is what releases the artwork hold taken at the
            // track boundary. A later repeat that settles on the same answer
            // must not publish: stations re-send the title for the whole
            // song, and every publication writes listening history on the
            // main actor.
            let sameAnswer = self.albumArtURL == resources.artworkURL
                && self.appleMusicURL == resources.appleMusicURL
            if sameAnswer, self.didPublishTrackResources {
                return
            }
            self.didPublishTrackResources = true
            self.albumArtURL = resources.artworkURL
            self.appleMusicURL = resources.appleMusicURL
            guard let station = self.activeStation else { return }
            if let metadata = self.nowPlaying {
                self.onTrackHeard?(
                    HeardTrack(
                        station: station,
                        track: metadata,
                        artworkURL: resources.artworkURL,
                        appleMusicURL: resources.appleMusicURL,
                    ),
                )
            }
            // Pushed even for a miss: the track-start push left the surface
            // holding the previous artwork, and only a `.resolved` answer
            // releases it back to the station's own art.
            self.nowPlayingCenter.update(
                station: station,
                track: self.nowPlaying,
                isPlaying: self.isOutputPlaying,
                artwork: .resolved(resources.artworkURL),
            )
        }
    }

    func configureRemoteCommands() {
        nowPlayingCenter.onPlay = { [weak self] in self?.resume() }
        nowPlayingCenter.onPause = { [weak self] in self?.pause() }
        nowPlayingCenter.onStop = { [weak self] in self?.stop() }
        nowPlayingCenter.onToggle = { [weak self] in self?.togglePlayPause() }
    }
}

private extension AudioStatus {
    var isSystemWide: Bool {
        switch self {
        case .interruptionBegan, .interruptionEnded, .routeLost, .routeAvailable, .mediaServicesReset:
            true
        case .buffering, .playing, .paused, .failed, .endOfStream:
            false
        }
    }
}
