import Clocks
import ConcurrencyExtras
import Foundation
import Observation
@testable import Playback
import RadioDirectory
import Testing

// Shared doubles and builders for the PlaybackController test suites.

@MainActor
final class FakeAudioOutput: AudioOutput {
    private var statusHandler: ((AudioStatusUpdate) -> Void)?
    var onStatusChange: ((AudioStatusUpdate) -> Void)? {
        get {
            guard let statusHandler else { return nil }
            return { [weak self] update in
                guard let self else { return }
                switch update.status {
                case .interruptionBegan, .interruptionEnded, .routeLost, .routeAvailable, .mediaServicesReset:
                    statusHandler(update)
                case .buffering, .playing, .paused, .failed, .endOfStream:
                    guard update.streamGeneration == nil,
                          let generation = self.startedStreamGenerations.last else {
                        statusHandler(update)
                        return
                    }
                    statusHandler(AudioStatusUpdate(update.status, streamGeneration: generation))
                }
            }
        }
        set {
            statusHandler = newValue
        }
    }

    var onTrackInfo: ((AudioTrackInfo) -> Void)?

    private(set) var startedURLs: [URL] = []
    private(set) var startedStreamGenerations: [UInt64] = []
    private(set) var stopCount = 0
    private(set) var resumeCount = 0
    private(set) var pauseCount = 0

    /// When true, `resume()` reports nothing back — standing in for a streaming
    /// engine that quietly refuses to resume a player whose stream is already
    /// gone (AudioStreaming's `resume()` no-ops unless its own state is exactly
    /// `.paused`; `AVPlayer.play()` does nothing for an ended item). This is the
    /// case the controller's resume watchdog exists for.
    var resumeSilentlyFails = false

    /// When true, `pause()` does not emit `.paused` synchronously — standing in
    /// for an engine whose pause acknowledgement arrives asynchronously.
    var pauseIsAsynchronous = false

    var startedURL: URL? {
        startedURLs.last
    }

    var stopCalled: Bool {
        stopCount > 0
    }

    func start(url: URL, streamGeneration: UInt64) {
        startedURLs.append(url)
        startedStreamGenerations.append(streamGeneration)
    }

    func pause() {
        pauseCount += 1
        guard pauseIsAsynchronous == false else { return }
        onStatusChange?(.paused)
    }

    func resume() {
        resumeCount += 1
        guard resumeSilentlyFails == false else { return }
        onStatusChange?(.playing)
    }

    func stop() {
        stopCount += 1
    }

    func emitTrackInfo(_ title: String?, _ artist: String?) {
        let generation = startedStreamGenerations.last ?? 0
        onTrackInfo?(AudioTrackInfo(title: title, artist: artist, streamGeneration: generation))
    }

    func emit(_ status: AudioStatus, generation: UInt64? = nil) {
        onStatusChange?(AudioStatusUpdate(status, streamGeneration: generation))
    }
}

/// Spy standing in for the system now-playing surface, so tests never touch
/// `MPRemoteCommandCenter.shared()` and can assert exactly what the lock screen
/// was told, and when.
@MainActor
final class NowPlayingPresenterSpy: NowPlayingPresenting {
    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onStop: (() -> Void)?
    var onToggle: (() -> Void)?

    enum Event: Equatable {
        case update(stationID: Station.ID, trackTitle: String?, isPlaying: Bool, artwork: NowPlayingArtwork)
        case clear
    }

    private(set) var events: [Event] = []

    var lastUpdate: Event? {
        events.last(where: { $0 != .clear })
    }

    /// Every artwork the controller pushed, in order — the sequence a Bluetooth
    /// head unit would have to keep up with.
    var artworkPushes: [NowPlayingArtwork] {
        events.compactMap { event in
            guard case let .update(_, _, _, artwork) = event else { return nil }
            return artwork
        }
    }

    func update(station: Station, track: NowPlayingMetadata?, isPlaying: Bool, artwork: NowPlayingArtwork) {
        events.append(.update(
            stationID: station.id,
            trackTitle: track?.title,
            isPlaying: isPlaying,
            artwork: artwork,
        ))
    }

    func clear() {
        events.append(.clear)
    }
}

func station(_ id: Station.ID = "kexp") -> Station {
    Station(
        id: id,
        name: "Station \(id)",
        genre: "Indie",
        listenerCount: 0,
        preferredStreamURL: URL(string: "https://example.com/\(id).aac"),
    )
}

/// Directory that counts `streamEndpoint(for:)` calls, so tests can assert the
/// controller reuses a resolved endpoint across reconnects instead of
/// re-resolving each attempt.
actor CountingRadioDirectory: RadioDirectoryProviding {
    private(set) var streamEndpointCallCount = 0
    private let base: BundledRadioDirectory

    init(stations: [Station]) {
        base = BundledRadioDirectory(stations: stations)
    }

    func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await base.topStations(limit: limit)
    }

    func genres() async throws(RadioDirectoryError) -> [Genre] {
        try await base.genres()
    }

    func stations(inGenre genre: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await base.stations(inGenre: genre, limit: limit)
    }

    func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await base.searchStations(matching: query, limit: limit)
    }

    func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint {
        streamEndpointCallCount += 1
        return try await base.streamEndpoint(for: station)
    }
}

@MainActor
func makeController(
    directory: any RadioDirectoryProviding,
    output: FakeAudioOutput,
    presenter: NowPlayingPresenterSpy = NowPlayingPresenterSpy(),
    maxReconnectAttempts: Int = 3,
    reconnectBaseDelay: Duration = .seconds(2),
    resumeWatchdogTimeout: Duration = .seconds(2),
    hintlessResumeWindow: Duration = .seconds(90),
    clock: any Clock<Duration> = ContinuousClock(),
) -> PlaybackController {
    PlaybackController(
        directory: directory,
        output: output,
        nowPlayingCenter: presenter,
        maxReconnectAttempts: maxReconnectAttempts,
        reconnectBaseDelay: reconnectBaseDelay,
        resumeWatchdogTimeout: resumeWatchdogTimeout,
        hintlessResumeWindow: hintlessResumeWindow,
        clock: clock,
    )
}

@MainActor
func makeController(
    stations: [Station],
    output: FakeAudioOutput,
    presenter: NowPlayingPresenterSpy = NowPlayingPresenterSpy(),
    pausedReleaseTimeout: Duration = .seconds(10 * 60),
    stallTimeout: Duration = .seconds(30),
    maxReconnectAttempts: Int = 3,
    reconnectBaseDelay: Duration = .seconds(2),
    resumeWatchdogTimeout: Duration = .seconds(2),
    hintlessResumeWindow: Duration = .seconds(90),
    clock: any Clock<Duration> = ContinuousClock(),
) -> PlaybackController {
    PlaybackController(
        directory: BundledRadioDirectory(stations: stations),
        output: output,
        nowPlayingCenter: presenter,
        pausedReleaseTimeout: pausedReleaseTimeout,
        stallTimeout: stallTimeout,
        maxReconnectAttempts: maxReconnectAttempts,
        reconnectBaseDelay: reconnectBaseDelay,
        resumeWatchdogTimeout: resumeWatchdogTimeout,
        hintlessResumeWindow: hintlessResumeWindow,
        clock: clock,
    )
}

@MainActor
func waitForStart(_ output: FakeAudioOutput, count: Int = 1) async {
    await waitUntil { output.startedURLs.count >= count }
}

/// Lets every job already queued, and the short chains they start, run before
/// the test continues. Only deterministic inside `withMainSerialExecutor`, where
/// every job (the main actor's and the global executor's) shares one FIFO queue;
/// call it only from tests in a `MainSerialExecutorTests` suite.
func drainMainQueue() async {
    await Task.megaYield()
}

/// A latch a fake can wait on until the test opens it, so a "slow" response is
/// held for exactly as long as the test needs instead of for a guessed number
/// of yields.
@MainActor
final class Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard isOpen == false else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let resumed = waiters
        waiters = []
        for waiter in resumed {
            waiter.resume()
        }
    }
}

/// Fails unless something is sleeping on `clock`. Timer tests call this before
/// asserting that a timer has not fired yet, and before cancelling one, so the
/// check cannot pass only because the timer never armed.
func expectSleeping(
    on clock: TestClock<Duration>,
    sourceLocation: SourceLocation = #_sourceLocation,
) async {
    await #expect(throws: (any Error).self, "nothing is sleeping on the clock", sourceLocation: sourceLocation) {
        try await clock.checkSuspension()
    }
}

/// Polls until `condition` holds or the deadline passes (same pattern as
/// SleepTimerTests.waitUntilFired, shared here for the timeout-driven suites).
@MainActor
func waitUntil(_ condition: () -> Bool, upTo seconds: TimeInterval = 30) async {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(seconds))
    while condition() == false, clock.now < deadline {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
final class ObservationToken {
    private(set) var isCancelled = false

    func cancel() {
        isCancelled = true
    }
}

/// Registers a one-property observation and re-arms it after each change, so
/// tests can record a sequence of values using the macOS 15-compatible
/// `withObservationTracking` API. Call `cancel()` on the returned token when the
/// test is done to stop further recursive re-registration. Must be called from
/// MainActor context.
@MainActor
@discardableResult
func observeChanges<Value>(
    of value: @escaping @MainActor () -> Value,
    onChange: @escaping @MainActor (Value) -> Void,
) -> ObservationToken {
    let token = ObservationToken()

    observeChanges(of: value, token: token, onChange: onChange)
    return token
}

@MainActor
private func observeChanges<Value>(
    of value: @escaping @MainActor () -> Value,
    token: ObservationToken,
    onChange: @escaping @MainActor (Value) -> Void,
) {
    withObservationTracking {
        // Read once to register the dependency; the test only cares about
        // subsequent changes, so the initial value is intentionally ignored.
        _ = value()
    } onChange: {
        // `onChange` fires before the triggering mutation is actually applied,
        // so reading `value()` synchronously here would still observe the old
        // value. Hop through a Task so the read lands after the mutation.
        Task { @MainActor in
            guard !token.isCancelled else { return }
            onChange(value())
            observeChanges(of: value, token: token, onChange: onChange)
        }
    }
}
