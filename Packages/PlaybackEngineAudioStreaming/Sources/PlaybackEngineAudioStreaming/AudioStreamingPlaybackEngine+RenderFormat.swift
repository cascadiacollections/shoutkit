import AudioStreaming
import AVFoundation

// Building and rebuilding `player` at the route's sample rate. Split out of
// AudioStreamingPlaybackEngine+Session.swift, which owns activation and is
// where `replacePlayer()` lives.
extension AudioStreamingPlaybackEngine {
    /// Installs a player that decodes at `outputSampleRate`. Callers reattach
    /// the equalizer and spatial audio; the mixer tap is reattached here
    /// because it belongs to the player, not to a preset.
    func installPlayer(outputSampleRate: Double) {
        playerOutputSampleRate = outputSampleRate
        let configuration = PlaybackRenderFormat.playerConfiguration(outputSampleRate: outputSampleRate)
        player = AudioPlayer(configuration: configuration)
        player.delegate = self
        reattachAudioTapsIfNeeded()
    }

    /// Rebuilds `player` when the active route's rate is not the one it was
    /// built at. No-op when they already match, which is the steady state of
    /// a locked-screen listen. A rebuild drops the current stream; callers
    /// are the activation path, before audio starts or as a resume that then
    /// rejoins. A route change mid-stream does not come through here — that
    /// would cut a listen that is already playing on the new route.
    func adoptActiveRouteSampleRate() {
        let rate = PlaybackRenderFormat.outputSampleRate(
            matching: AVAudioSession.sharedInstance().sampleRate,
        )
        guard rate != playerOutputSampleRate else { return }
        Self.logger.info(
            """
            Rebuilding the player at \(rate, privacy: .public) Hz \
            to match the route (was \(self.playerOutputSampleRate, privacy: .public) Hz)
            """,
        )
        installPlayer(outputSampleRate: rate)
        reattachEqualizerIfNeeded()
        reattachSpatialAudioIfNeeded()
        // The silence armed before activation was on the player just dropped.
        silenceForUpcomingPlayback()
    }
}
