import Foundation
import Observation
import RadioDirectory

/// App-wide, observable playback state. Injected through the SwiftUI environment so
/// the mini-player, Now Playing screen, and every station row read and drive the same
/// playback. Owns the ``AudioOutput`` and mirrors its status into ``PlaybackState``.
@MainActor
@Observable
public final class PlaybackController {
    /// `internal(set)` (not `private(set)`) so the wiring extension in
    /// PlaybackController+Internals.swift can drive these; the public read
    /// surface is unchanged.
    /// The current playback state. Observe this rather than the engine.
    public internal(set) var state: PlaybackState = .idle

    /// Track metadata for what is playing now, or `nil` when the stream has
    /// sent none yet. Cleared on a track change, a fresh start, and stop.
    public internal(set) var nowPlaying: NowPlayingMetadata?

    /// The resolved album art URL for the current track, or `nil` when no
    /// track metadata is available, the lookup is still in progress, or the
    /// lookup returned no result. Consumers fall back to the station's own
    /// artwork URL when this is `nil`.
    public internal(set) var albumArtURL: URL?

    /// A link that opens the current track in Apple Music, or `nil` when no
    /// track metadata is available, the lookup is still in progress, or the
    /// catalog has no page for it. Follows the same lifecycle as
    /// ``albumArtURL``: cleared on a track change, a fresh start, and stop, but
    /// preserved across an automatic reconnect so the last-known link stays
    /// available while the stream re-buffers (ICY repopulates it on success).
    public internal(set) var appleMusicURL: URL?

    /// Whether a connection attempt is recovering a stream that had already
    /// started. Views use this to distinguish Connecting from Reconnecting.
    public internal(set) var isReconnecting = false

    /// Invoked whenever a station is chosen for playback. The app layer uses this
    /// to log recents so Playback does not depend on the persistence layer.
    /// (An event hook, deliberately — `state`/`nowPlaying` are @Observable and
    /// consumers follow them with `Observations`; a play is a discrete action.)
    @ObservationIgnored public var onStationPlayed: ((Station) -> Void)?

    /// Invoked when parsed now-playing track metadata is received for the active
    /// station (and again when Apple Music resolution completes for that track).
    /// The app layer uses this to persist local listening history.
    @ObservationIgnored public var onTrackHeard: ((HeardTrack) -> Void)?

    /// Resolves supplemental resources (album art + Apple Music link) for a
    /// track. Injected by the app layer so the Playback package stays free of
    /// any artwork/UI dependency. The closure runs on the main actor (hop off
    /// it internally for network work) and should return ``TrackResources/none``
    /// on failure or when the feature is disabled. Called once per unique track
    /// change.
    @ObservationIgnored public var trackResourcesProvider: (@MainActor (AudioTrackInfo) async -> TrackResources)?

    /// Whether a stream that plays through to the end of its content should
    /// start over instead of stopping. Read at the moment the stream ends, so
    /// flipping the setting takes effect on the next end-of-stream rather than
    /// only on the next station choice.
    ///
    /// Defaults to "no" — a station that broadcasts a fixed-length programme
    /// (NPR's hourly newscast is the reported case) should play once and stop,
    /// the way every other player treats it. Looping is what the listener asks
    /// for by opting in, not what a finished broadcast does on its own.
    @ObservationIgnored public var isStreamLoopingEnabledProvider: (@MainActor () -> Bool) = { false }

    /// Network kind, host warmth, and the sink for time-to-first-audio samples
    /// (``TimeToFirstAudioSample``). Read when each ``play(_:trigger:)`` starts.
    @ObservationIgnored public var timeToFirstAudio = TimeToFirstAudioHooks()

    public var currentStation: Station? {
        activeStation
    }

    /// Whether the active ``AudioOutput`` can apply an ``EqualizerPreset``.
    /// `false` for engines with no supported way to insert a filter into their
    /// render chain (`AVPlayer`-backed engines, and any ``AudioOutput`` test
    /// double that isn't also a ``RadioPlaybackEngine``) — settings UI should
    /// hide the equalizer control entirely rather than show one that does
    /// nothing.
    public var supportsEqualizer: Bool {
        (output as? any RadioPlaybackEngine)?.supportsEqualizer ?? false
    }

    /// Applies `preset` to the active output's equalizer, if it has one. A
    /// no-op when ``supportsEqualizer`` is `false`.
    public func setEqualizerPreset(_ preset: EqualizerPreset) {
        (output as? any RadioPlaybackEngine)?.setEqualizerPreset(preset)
    }

    /// Applies the persisted preset the user last chose, given its stored raw
    /// value. Ignores a value that no longer maps to a case, which is what a
    /// preset removed in a later release leaves behind in `UserDefaults`.
    public func restoreEqualizerPreset(rawValue: Int) {
        guard let preset = EqualizerPreset(rawValue: rawValue) else { return }
        setEqualizerPreset(preset)
    }

    // These are `internal` rather than `private` because the wiring lives in a
    // sibling extension file (PlaybackController+Internals.swift); nothing here
    // is part of the public API.
    @ObservationIgnored var activeStation: Station?
    @ObservationIgnored let directory: any RadioDirectoryProviding
    @ObservationIgnored let output: any AudioOutput
    @ObservationIgnored let nowPlayingCenter: any NowPlayingPresenting
    @ObservationIgnored var resolveTask: Task<Void, Never>?
    @ObservationIgnored var albumArtTask: Task<Void, Never>?
    /// Set once the current track's lookup has been published, including a miss.
    @ObservationIgnored var didPublishTrackResources = false

    /// The streams resolved for `activeStation` (one, or a playlist's
    /// entries), reused across reconnect attempts so a flaky stream doesn't
    /// re-run resolution (a `.pls` fetch + parse, a `byuuid` round-trip for a
    /// Radio-Browser station that lost its snapshot URL) on every backoff.
    /// Cleared on a fresh ``play(_:trigger:)`` so a genuinely new choice always
    /// re-resolves. See PlaybackController+Playlists.swift.
    @ObservationIgnored var streamCandidates: StreamCandidates?
    /// Reads a station URL that is a playlist. `nil` plays every URL as it is.
    @ObservationIgnored let playlistResolver: PlaylistResolver?
    /// The station whose URL was last checked for being an unnamed playlist,
    /// so a station is checked at most once per choice.
    @ObservationIgnored var playlistProbedStationID: Station.ID?

    /// Battery hygiene windows (see the schedule methods below). Both are
    /// injectable so tests can use short values; there is deliberately no
    /// user-facing setting — this is invisible housekeeping.
    @ObservationIgnored let pausedReleaseTimeout: Duration
    @ObservationIgnored let pausedReleaseTimer: OneShotTimer
    @ObservationIgnored let stallTimeout: Duration
    @ObservationIgnored let stallCeilingTimer: OneShotTimer

    /// How long a resume may go unacknowledged before the stream is rejoined
    /// (see ``scheduleResumeWatchdog(for:)``). Injectable so tests don't wait
    /// seconds; no user-facing setting.
    @ObservationIgnored let resumeWatchdogTimeout: Duration
    @ObservationIgnored let resumeWatchdogTimer: OneShotTimer

    /// Bounded auto-reconnect. See ``attemptReconnect(for:fallback:)``.
    @ObservationIgnored let maxReconnectAttempts: Int
    @ObservationIgnored let reconnectBaseDelay: Duration
    @ObservationIgnored let reconnectTimer: OneShotTimer
    @ObservationIgnored var reconnectAttempts = 0
    /// How long a stream must play before a drop earns a fresh reconnect
    /// budget. A station that hangs up a few seconds after every rejoin
    /// reaches `.playing` each time; refilling the budget there retried it
    /// forever. See ``attemptReconnect(for:fallback:)``.
    @ObservationIgnored let stablePlaybackWindow: Duration
    /// Time since the stream last reached `.playing`, or `nil` when it has not
    /// since the last reconnect attempt.
    @ObservationIgnored var timeSincePlaying: (@Sendable () -> Duration)?
    @ObservationIgnored let clock: any Clock<Duration>
    @ObservationIgnored var tapToAudioTrace: TapToAudioLatencyTrace?

    /// False until `output.start` has run for the active station.
    @ObservationIgnored var outputStarted = false
    @ObservationIgnored var activeStreamGeneration: UInt64 = 0
    /// The listener's latest transport intent. Engine callbacks may arrive
    /// asynchronously; none may turn audio back on after this becomes false.
    @ObservationIgnored var playbackRequested = false

    /// Set when the system interrupts playback that was active, so playback can
    /// resume automatically when the interruption ends. Armed per interruption
    /// (see ``handleInterruptionBegan(station:)``) — never left set across one.
    @ObservationIgnored var resumeAfterInterruption = false
    /// Held only when an active route loss paused this controller's playback.
    @ObservationIgnored var resumeAfterRouteChange = false

    /// Whether an interruption that ends *without* the system's resume hint may
    /// still resume playback, which holds only for the window below (see
    /// ``handleInterruptionEnded(shouldResume:otherAudioIsPlaying:)``).
    @ObservationIgnored var mayResumeWithoutSystemHint = false

    /// How long after an interruption begins a hintless end may still resume.
    /// Long enough to cover a call, an alarm, or a Siri exchange; short enough
    /// that a listener who moved on to another app for a while isn't surprised by
    /// radio starting itself. Injectable like the other windows; no user setting.
    @ObservationIgnored let hintlessResumeWindow: Duration
    @ObservationIgnored let hintlessResumeWindowTimer: OneShotTimer

    /// Designated initializer with every collaborator explicit — what tests use.
    /// The iOS production defaults live in the convenience initializer (in
    /// PlaybackControllerPlatform.swift) so this type (and its tests) build on
    /// platforms without AVAudioSession/UIKit.
    public init(
        directory: any RadioDirectoryProviding,
        output: any AudioOutput,
        nowPlayingCenter: any NowPlayingPresenting,
        pausedReleaseTimeout: Duration = .seconds(10 * 60),
        stallTimeout: Duration = .seconds(30),
        maxReconnectAttempts: Int = 3,
        reconnectBaseDelay: Duration = .seconds(2),
        stablePlaybackWindow: Duration = .seconds(30),
        resumeWatchdogTimeout: Duration = .seconds(2),
        hintlessResumeWindow: Duration = .seconds(90),
        clock: any Clock<Duration> = ContinuousClock(),
        playlistResolver: PlaylistResolver? = nil,
    ) {
        self.directory = directory
        self.playlistResolver = playlistResolver
        self.output = output
        self.nowPlayingCenter = nowPlayingCenter
        self.pausedReleaseTimeout = pausedReleaseTimeout
        self.pausedReleaseTimer = OneShotTimer(clock: clock)
        self.stallTimeout = stallTimeout
        self.stallCeilingTimer = OneShotTimer(clock: clock)
        self.maxReconnectAttempts = maxReconnectAttempts
        self.reconnectBaseDelay = reconnectBaseDelay
        self.reconnectTimer = OneShotTimer(clock: clock)
        self.stablePlaybackWindow = stablePlaybackWindow
        self.clock = clock
        self.resumeWatchdogTimeout = resumeWatchdogTimeout
        self.resumeWatchdogTimer = OneShotTimer(clock: clock)
        self.hintlessResumeWindow = hintlessResumeWindow
        self.hintlessResumeWindowTimer = OneShotTimer(clock: clock)

        configureOutput()
        configureRemoteCommands()
    }

    // MARK: - Intents

    /// Starts playing `station`, replacing anything already playing.
    ///
    /// Resolves the station's stream endpoint, then drives the ``AudioOutput``.
    /// Failures surface through ``state`` as ``PlaybackState/failed(_:)``
    /// rather than being thrown.
    ///
    /// - Parameters:
    ///   - station: The station to play.
    ///   - trigger: Where the request came from, for time to first audio.
    public func play(_ station: Station, trigger: PlayTrigger = .tap) {
        reconnectAttempts = 0
        tapToAudioTrace?.cancel()
        tapToAudioTrace = TapToAudioLatencyTrace(
            stationID: station.id, trigger: trigger, hooks: timeToFirstAudio, clock: clock,
        )
        // A fresh choice always re-resolves; the cache exists only to spare
        // reconnect attempts from repeating resolution for the same station.
        streamCandidates = nil
        playlistProbedStationID = nil
        playbackRequested = true
        isReconnecting = false
        startPlayback(of: station)
        onStationPlayed?(station)
    }

    /// Pauses playback, and cancels any pending auto-reconnect.
    ///
    /// A user pause outranks a reconnect that is already scheduled — otherwise
    /// a stream the listener just stopped resurrects itself.
    public func pause() {
        playbackRequested = false
        isReconnecting = false
        resumeAfterRouteChange = false
        // A user pause must win over a pending auto-reconnect, or a stream the
        // user just stopped would resurrect itself when the reconnect fires.
        reconnectTimer.cancel()
        // Likewise over a resume that is still waiting to be acknowledged: the
        // watchdog would otherwise rejoin a stream the user just paused.
        resumeWatchdogTimer.cancel()
        // Likewise over a pending stall ceiling, which would otherwise retire
        // the stream generation and strand `.buffering` before an async pause lands.
        stallCeilingTimer.cancel()
        // Likewise it must win over a pending interruption auto-resume: pausing
        // during a phone call means "stay paused" when the call ends.
        disarmInterruptionResume()
        if case .failed = state { // Nothing to pause; `.paused` would hide the error and Retry.
            return
        }
        // Pausing while the stream endpoint is still resolving must cancel the
        // pending start, or audio would begin after the user asked it not to.
        if case let .loading(station) = state {
            resolveTask?.cancel()
            tapToAudioTrace?.cancel()
            tapToAudioTrace = nil
            if outputStarted {
                retireActiveStreamGeneration()
                output.stop()
                outputStarted = false
            }
            state = .paused(station)
            pushNowPlaying(for: station, isPlaying: false)
            schedulePausedRelease()
            return
        }
        if pauseTornDownOutputIfNeeded() {
            resolveTask?.cancel()
            return
        }
        output.pause()
    }

    /// Resumes the paused station. No-op when nothing is active.
    ///
    /// Live streams reconnect to the live edge rather than resuming from the
    /// paused position, so expect ``PlaybackState/buffering(_:)`` first.
    public func resume() {
        guard let station = activeStation else { return }

        switch state {
        case .paused:
            playbackRequested = true
            if outputStarted {
                pausedReleaseTimer.cancel()
                // Armed before the call, so an output that acknowledges the
                // resume synchronously cancels the watchdog rather than racing
                // it (see `scheduleResumeWatchdog(for:)`).
                scheduleResumeWatchdog(for: station)
                output.resume()
            } else {
                // Paused during loading, or the paused-release timeout tore
                // the player down: nothing to resume, so restart the stream.
                startPlayback(of: station)
            }
        case .failed:
            playbackRequested = true
            startPlayback(of: station)
        default:
            break
        }
    }

    /// Toggles play/pause for the currently active station.
    public func togglePlayPause() {
        switch state {
        case .playing, .buffering, .loading:
            pause()
        case .paused, .failed:
            resume()
        case .idle:
            break
        }
    }

    /// Plays the station if it isn't the active one; otherwise toggles play/pause.
    public func toggle(_ station: Station) {
        if activeStation?.id == station.id {
            togglePlayPause()
        } else {
            play(station)
        }
    }

    /// Stops playback, releases the stream, and clears ``nowPlaying``.
    public func stop() {
        playbackRequested = false
        isReconnecting = false
        tapToAudioTrace?.cancel()
        tapToAudioTrace = nil
        resolveTask?.cancel()
        albumArtTask?.cancel()
        albumArtTask = nil
        pausedReleaseTimer.cancel()
        stallCeilingTimer.cancel()
        reconnectTimer.cancel()
        resumeWatchdogTimer.cancel()
        reconnectAttempts = 0
        resumeAfterRouteChange = false
        retireActiveStreamGeneration()
        output.stop()
        activeStation = nil
        state = .idle
        nowPlaying = nil
        albumArtURL = nil
        appleMusicURL = nil
        didPublishTrackResources = false
        outputStarted = false
        disarmInterruptionResume()
        nowPlayingCenter.clear()
    }

    // MARK: - Per-station phase

    /// The phase to render for `station` in a list or grid.
    ///
    /// Returns ``StationPlaybackPhase/idle`` for every station except the
    /// active one, so a row can bind to this without knowing what else is
    /// playing.
    ///
    /// - Parameter station: The station whose row is being rendered.
    /// - Returns: That station's phase relative to current playback.
    public func phase(for station: Station) -> StationPlaybackPhase {
        guard activeStation?.id == station.id else { return .idle }

        switch state {
        case .loading, .buffering:
            return .loading
        case .playing:
            return .playing
        case .paused:
            return .paused
        case let .failed(error):
            return .failed(error)
        case .idle:
            return .idle
        }
    }
}
