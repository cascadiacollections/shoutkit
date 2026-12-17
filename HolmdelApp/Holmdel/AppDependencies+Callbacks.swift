#if DEBUG
    // Debug-only: DebugSupport is a dynamic framework that Release strips from
    // the bundle, so nothing in Release may reference it (DECISIONS.md, 2026-11-07).
    import DebugSupport
#endif
import DesignSystem
import Foundation
import Persistence
import Playback
import RadioDirectory
#if canImport(WatchConnectivity)
    import WatchConnectivity
#endif

// Everything that happens *after* the graph exists: the app-layer closures
// `PlaybackController` calls back into, and the watch sync one of them feeds.
// Split out of AppDependencies.swift so `bootstrap()` reads as construction
// only, and for the 400-line `file_length` limit CI enforces via
// `swiftlint --strict`.

extension AppDependencies {
    private static let watchLastStationSync = PhoneWatchLastStationSync()

    /// Wires the controller's app-layer callbacks: recents + play reporting on
    /// station change, local listening history on each heard track, and the
    /// gated album-art / Apple Music resolver.
    static func configureCallbacks(
        for controller: PlaybackController,
        store: LibraryStore,
        settings: SettingsStore,
        playReporter: any StationPlayReporting?,
    ) {
        controller.onStationPlayed = { station in
            store.logRecent(station)
            watchLastStationSync.publish(station: station)
            // Radio-Browser etiquette: report plays so the community directory
            // can rank popularity. Fire-and-forget; never affects playback.
            // User-toggleable in Settings (the README privacy story promises it).
            if settings.isPlayReportingEnabled, let playReporter {
                Task {
                    await playReporter.reportPlay(stationID: station.id)
                }
            }
        }

        controller.onTrackHeard = { heard in
            store.logRecentlyHeardTrack(
                station: heard.station,
                title: heard.track.title,
                artist: heard.track.artist,
                heardAt: heard.track.receivedAt,
                artworkURL: heard.artworkURL,
                appleMusicURL: heard.appleMusicURL,
            )
        }

        // Read at each end-of-stream rather than captured, so flipping the
        // toggle applies to the programme already playing.
        controller.isStreamLoopingEnabledProvider = {
            settings.isStreamLoopingEnabled
        }

        // Best-effort album art + Apple Music link from a single iTunes Search
        // API hit. Gated here, at the source, so opting out stops the
        // supplemental network request itself — the toggle lives under Privacy
        // and must mean what it says. The views also read the setting reactively
        // (flipping it updates the UI immediately); the lock screen follows on
        // the next track change.
        controller.trackResourcesProvider = { track in
            guard settings.isAlbumArtEnabled else { return .none }
            let match = await AlbumArtLookup.lookup(artist: track.artist, title: track.title)
            return TrackResources(artworkURL: match.artworkURL, appleMusicURL: match.appleMusicURL)
        }
    }

    /// Time to first audio: the network kind from the process's path monitor,
    /// host warmth from the prewarmer's ledger, and each sample to Pulse in
    /// Debug. Release keeps only the controller's own log line: ShoutKit has no
    /// analytics, so the bucketed fields go nowhere else.
    static func configureTimeToFirstAudio(
        for controller: PlaybackController,
        prewarmer: StationConnectionPrewarmer,
    ) {
        controller.timeToFirstAudio = TimeToFirstAudioHooks(
            networkKind: { SystemNetworkPathMonitor.shared.currentPath?.kind ?? .unknown },
            isHostWarm: { prewarmer.isHostWarm(for: $0) },
            report: { sample in
                #if DEBUG
                    let milliseconds = sample.duration.components.seconds * 1000
                        + sample.duration.components.attoseconds / 1_000_000_000_000_000
                    DebugPlaybackLog.recordTimeToFirstAudio(
                        milliseconds: Int(milliseconds),
                        fields: sample.redactedFields,
                    )
                #endif
            },
        )
    }

    /// The sleep timer, which *pauses* rather than stops: the mini-player
    /// survives, so resuming in the morning is one tap rather than a re-search.
    static func makeSleepTimer(for controller: PlaybackController) -> SleepTimer {
        let sleepTimer = SleepTimer()
        sleepTimer.onFire = { [weak controller] in
            controller?.pause()
        }
        return sleepTimer
    }
}

#if canImport(WatchConnectivity)

    private final class PhoneWatchLastStationSync: NSObject, WCSessionDelegate {
        private enum Keys {
            static let lastStation = "watchSync.lastStation"
        }

        private let session: WCSession?
        private let encoder = JSONEncoder()

        override init() {
            if WCSession.isSupported() {
                let session = WCSession.default
                self.session = session
            } else {
                session = nil
            }
            super.init()
            self.session?.delegate = self
            self.session?.activate()
        }

        func publish(station: Station) {
            guard let session,
                  session.activationState == .activated,
                  session.isWatchAppInstalled else { return }
            // Best effort: watch handoff should never block local playback state.
            guard let encoded = try? encoder.encode(station) else { return }
            // Best effort: WCSession will deliver a newer context on the next play.
            try? session.updateApplicationContext([Keys.lastStation: encoded])
        }

        func session(
            _: WCSession,
            activationDidCompleteWith _: WCSessionActivationState,
            error _: Error?,
        ) {}

        func sessionDidBecomeInactive(_: WCSession) {}

        func sessionDidDeactivate(_ session: WCSession) {
            session.activate()
        }
    }

#else

    private final class PhoneWatchLastStationSync {
        func publish(station _: Station) {}
    }

#endif
