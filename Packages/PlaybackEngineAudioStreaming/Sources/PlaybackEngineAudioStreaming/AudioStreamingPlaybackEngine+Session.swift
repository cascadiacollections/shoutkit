import AudioStreaming
import AVFoundation
import Foundation
import os
import Playback

// `AudioStreamingPlaybackEngine`'s ownership of `AVAudioSession`: configuration,
// activation (and the retries an OS disruption makes necessary), teardown, and
// the notifications through which the system announces a disruption —
// interruptions, route changes, and a media-services reset. AudioStreaming
// deliberately doesn't touch the session, so all of it is ours. Split out of
// AudioStreamingPlaybackEngine.swift for the 400-line `file_length` limit CI
// enforces via `swiftlint --strict`, the same remedy as the
// `PlaybackController+Internals`/`+Recovery` splits.

extension AudioStreamingPlaybackEngine {
    private static let sessionDeactivationRetryDelay: Duration = .milliseconds(150)

    /// Backoff between reactivation attempts. `setActive(true)` legitimately fails
    /// for a moment either side of an OS disruption — the tail of a phone call,
    /// Siri still holding the session, a route still settling — and the failure
    /// used to be swallowed, so playback resumed into a session it never got and
    /// produced no audio at all. One immediate attempt plus these four retries
    /// (five in total, ~3.55 s of waiting) covers that window without spinning.
    private static let sessionActivationRetryDelays: [Duration] = [
        .milliseconds(150),
        .milliseconds(400),
        .seconds(1),
        .seconds(2),
    ]

    /// One-time session configuration, reapplied after a media-services reset
    /// (which wipes it). Category/policy are also reasserted on every activation,
    /// since that's cheap and idempotent.
    func configureSession() {
        let session = AVAudioSession.sharedInstance()
        configureCategory(of: session)
        do {
            // Ordinary system alerts (messages, mail, most notification sounds)
            // then duck this stream instead of interrupting it. Without this a
            // single notification could pause live radio — and, if iOS omitted
            // the resume hint, leave it paused until the listener noticed.
            // Genuine interruptions (calls, alarms, Siri) still arrive normally.
            try session.setPrefersNoInterruptionsFromSystemAlerts(true)
        } catch {
            Self.logger.error(
                "Could not prefer no interruptions from system alerts: \(String(describing: error), privacy: .public)",
            )
        }
    }

    /// `.longFormAudio` is the route-sharing policy Apple specifies for music and
    /// radio: it's what makes this app the system's long-form audio app for
    /// AirPlay 2 routing and volume handling on shared routes (the watch engine
    /// already asked for it). Falling back to the default policy matters more
    /// than the policy itself — a throwing `setCategory` must not be the reason
    /// the session never activates and the stream plays silently.
    private func configureCategory(of session: AVAudioSession) {
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        } catch {
            Self.logger.error(
                "Long-form audio category failed, falling back: \(String(describing: error), privacy: .public)",
            )
            try? session.setCategory(.playback, mode: .default)
        }
    }

    /// Runs `body` with an active audio session, retrying activation on a short
    /// backoff when the system refuses it (see `sessionActivationRetryDelays`).
    /// If activation never succeeds the stream is *not* started: a player fed by
    /// an inactive session buffers audio nobody can hear while the app reports
    /// playing. A retryable failure is reported instead, so the controller's
    /// bounded reconnect owns the next attempt.
    func withActiveSession(_ body: @escaping @MainActor () -> Void) {
        cancelPendingSessionActivation()
        if activateSession() {
            body()
            return
        }

        sessionActivationTask = Task { @MainActor [weak self] in
            for delay in Self.sessionActivationRetryDelays {
                try? await Task.sleep(for: delay)
                guard Task.isCancelled == false, let self else { return }
                if self.activateSession() {
                    self.sessionActivationTask = nil
                    body()
                    return
                }
            }
            guard Task.isCancelled == false, let self else { return }
            self.sessionActivationTask = nil
            Self.logger.error("Audio session stayed unavailable; reporting a retryable failure")
            self.reportFailure(.streamFailed("The audio session was unavailable."))
        }
    }

    func cancelPendingSessionActivation() {
        sessionActivationTask?.cancel()
        sessionActivationTask = nil
    }

    /// - Returns: whether the session is active. The result is the point: the
    ///   `try?` this replaced hid a failed activation behind a player that then
    ///   played to nobody.
    private func activateSession() -> Bool {
        sessionDeactivationTask?.cancel()
        let session = AVAudioSession.sharedInstance()
        configureCategory(of: session)
        do {
            try session.setActive(true)
            return true
        } catch {
            Self.logger.error(
                "Audio session activation failed: \(String(describing: error), privacy: .public)",
            )
            return false
        }
    }

    func deactivateSessionAfterStop() async {
        let session = AVAudioSession.sharedInstance()

        for attempt in 0 ..< 5 {
            guard Task.isCancelled == false else { return }
            do {
                try session.setActive(false, options: [.notifyOthersOnDeactivation])
                return
            } catch {
                guard Self.shouldRetrySessionDeactivation(error), attempt < 4 else {
                    Self.logger.error(
                        "Audio session deactivation failed after stop: \(String(describing: error), privacy: .public)",
                    )
                    return
                }
                try? await Task.sleep(for: Self.sessionDeactivationRetryDelay)
            }
        }
    }

    private static func shouldRetrySessionDeactivation(_ error: any Error) -> Bool {
        let nsError = error as NSError
        guard let code = AVAudioSession.ErrorCode(rawValue: nsError.code) else {
            return false
        }
        return code == .isBusy
    }

    // MARK: - OS disruptions

    /// Observers use queue: .main throughout, so MainActor.assumeIsolated is safe
    /// inside them. One method per notification: together they overran the
    /// 50-line `function_body_length` budget, and each reads better alone anyway.
    func observeAudioSessionNotifications() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observeInterruptions(on: session, with: center)
        observeRouteChanges(on: session, with: center)
        observeMediaServicesReset(with: center)
    }

    private func observeInterruptions(on session: AVAudioSession, with center: NotificationCenter) {
        notificationTokens.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main,
        ) { [weak self] notification in
            guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType)
            else {
                return
            }

            let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)

            MainActor.assumeIsolated {
                guard let self else { return }
                switch type {
                case .began:
                    // A pending activation retry belongs to the state before the
                    // interruption, and the session isn't ours to take during one.
                    self.cancelPendingSessionActivation()
                    self.onStatusChange?(AudioStatusUpdate(.interruptionBegan))
                case .ended:
                    // Read live rather than captured: `AVAudioSession` isn't
                    // Sendable, and this is the moment the answer matters.
                    let otherAudioIsPlaying = AVAudioSession.sharedInstance().isOtherAudioPlaying
                    Self.logger.info(
                        """
                        Interruption ended (shouldResume: \(shouldResume, privacy: .public), \
                        otherAudioIsPlaying: \(otherAudioIsPlaying, privacy: .public))
                        """,
                    )
                    self.onStatusChange?(AudioStatusUpdate(.interruptionEnded(
                        shouldResume: shouldResume,
                        otherAudioIsPlaying: otherAudioIsPlaying,
                    )))
                @unknown default:
                    break
                }
            }
        })
    }

    private func observeRouteChanges(on session: AVAudioSession, with center: NotificationCenter) {
        notificationTokens.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main,
        ) { [weak self] notification in
            guard let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
            else {
                return
            }

            MainActor.assumeIsolated {
                guard let self else { return }
                switch reason {
                case .oldDeviceUnavailable:
                    // Headphones unplugged: pause rather than continue on the speaker.
                    guard self.isPlayerActive else { return }
                    self.onStatusChange?(AudioStatusUpdate(.routeLost))
                case .newDeviceAvailable:
                    self.onStatusChange?(AudioStatusUpdate(.routeAvailable))
                case .unknown, .categoryChange, .override, .wakeFromSleep,
                     .noSuitableRouteForCategory, .routeConfigurationChange:
                    break
                @unknown default:
                    break
                }
            }
        })
    }

    /// `object: nil` deliberately: unlike the interruption and route-change
    /// notifications, this one is not documented as posted by the session
    /// instance, and a mismatched object filter would silently never fire — which
    /// is also why this one takes no `session` parameter.
    private func observeMediaServicesReset(with center: NotificationCenter) {
        notificationTokens.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleMediaServicesReset()
            }
        })
    }

    /// Whether the player is producing — or about to produce — audio.
    private var isPlayerActive: Bool {
        player.state == .playing || player.state == .bufferring
    }

    /// The audio server crashed and restarted. Every audio object in the process
    /// is now dead — including the `AVAudioEngine` inside AudioStreaming's player
    /// — and the session's configuration went with it, so no amount of retrying
    /// the *existing* player recovers: playback stayed silent until the app was
    /// relaunched. Rebuild both, then report a media-services reset so the
    /// controller cancels pending playback and waits for a fresh listener action.
    private func handleMediaServicesReset() {
        Self.logger.error("Media services were reset; rebuilding the player and audio session")
        cancelPendingSessionActivation()
        sessionDeactivationTask?.cancel()
        sessionDeactivationTask = nil
        replacePlayer()
        configureSession()
        reattachEqualizerIfNeeded()
        reattachSpatialAudioIfNeeded()
        // Always announce the reset without restarting playback. The engine's
        // currentURL is still nil while the controller resolves an initial
        // endpoint, but the controller may already own an active selection that
        // must be cancelled before it can start against the rebuilt session.
        // With no active selection the controller safely ignores this event.
        onStatusChange?(AudioStatusUpdate(.mediaServicesReset))
    }

    /// Replaces the player, dropping the old one. Callers reattach enabled
    /// effects after any required session setup.
    func replacePlayer() {
        // Dropping the replaced player outright is safe again as of
        // AudioStreaming 1.4.5, which carries
        // <https://github.com/dimitris-c/AudioStreaming/pull/138>: its
        // `DispatchTimerSource.deinit` now resumes only a *suspended* source, so
        // an abandoned reading entry whose `RemoteAudioSource` still holds an
        // activated retry timer no longer over-resumes and aborts inside
        // libdispatch. The pinned commit also stops the hardware in
        // `AudioPlayer.deinit` before freeing the buffers the IO thread renders
        // into (#148). Late callbacks from the replaced player are dropped by the
        // player-identity check in the delegate methods. (The 1.4.4 workaround
        // this replaces — `stop()` plus a one-second `withExtendedLifetime` — is
        // in DECISIONS.md 2026-09-07 and 2026-09-21.)
        player = Self.makePlayer()
        player.delegate = self
        reattachAudioTapsIfNeeded()
    }

    /// Builds every player the engine uses.
    ///
    /// On Mac Catalyst the output goes through `AVSampleBufferAudioRenderer`
    /// instead of an output audio unit: picking an AirPlay device in the route
    /// picker does not reroute an output unit there, so playback went silent and
    /// multi-room could not work (upstream AudioStreaming PR 158, carried in our
    /// fork until it merges; DECISIONS.md 2026-11-29). iPhone, iPad and tvOS keep
    /// the output unit, where the session route already covers AirPlay.
    ///
    /// The renderer is fed up to `maxBufferedSeconds` ahead of what is heard.
    /// Progress, item callbacks and ICY titles are delayed to match; the audio
    /// taps (level meter) are not, so on the Mac they run up to that far ahead.
    nonisolated static func makePlayer() -> AudioPlayer {
        #if targetEnvironment(macCatalyst)
            // `AudioPlayerConfiguration.default`'s values (its fields are not
            // public), changing only the output. 4 s is the value the PR's
            // author runs with; it is the only one tested against AirPlay.
            AudioPlayer(configuration: AudioPlayerConfiguration(
                flushQueueOnSeek: false,
                bufferSizeInSeconds: 10,
                secondsRequiredToStartPlaying: 1,
                gracePeriodAfterSeekInSeconds: 0.5,
                secondsRequiredToStartPlayingAfterBufferUnderrun: 7,
                enableLogs: false,
                outputMode: .sampleBufferRenderer(maxBufferedSeconds: 4),
            ))
        #else
            AudioPlayer()
        #endif
    }
}
