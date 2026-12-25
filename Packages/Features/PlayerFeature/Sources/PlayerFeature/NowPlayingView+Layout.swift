import AudioLevelsUI
import DesignSystem
import Playback
import PlayerFeatureCore
import RadioDirectory
import SwiftUI

// Adaptive layouts for the full player. Kept separate from the controls so the
// main view remains readable and within the project's type-length budget.
extension NowPlayingView {
    func verticalContent(
        playback: PlaybackController,
        station: Station,
        size: CGSize,
    ) -> some View {
        VStack(spacing: ShoutKitSpacing.large) {
            // Room for the sheet's grabber, which is drawn over the content.
            Color.clear.frame(height: ShoutKitSpacing.small)
            // The slack is split above the artwork and below the meter
            // (DECISIONS.md, 2026-09-03). All of it in one place was tried
            // twice during the redesign: under the title it left a void in
            // the middle of the sheet, and either side of the meter it left
            // the meter adrift in one.
            Spacer(minLength: 0)
            artwork(playback, station: station, size: verticalArtworkSize(in: size))
            // The meter belongs to the title: it is the sign that the stream
            // named above it is alive (see `levelMeter`).
            VStack(spacing: ShoutKitSpacing.small) {
                titleBlock(playback: playback, station: station)
                levelMeter(playback)
            }
            Spacer(minLength: 0)
            transportControls(playback: playback, station: station)
            routePicker.padding(.bottom, ShoutKitSpacing.large)
        }
        .padding(.horizontal, ShoutKitSpacing.large)
        // In a sheet wider than a phone the column stops growing and is
        // centred, so the title starts nearer the artwork's edge than the
        // edge of the sheet. Further out than on a phone, still.
        .frame(maxWidth: verticalColumnLimit.map { $0 + ShoutKitSpacing.large * 2 })
        .frame(maxWidth: .infinity, minHeight: size.height)
    }

    private var verticalColumnLimit: CGFloat? {
        NowPlayingLayout.verticalColumnWidthLimit(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
    }

    func compactContent(
        playback: PlaybackController,
        station: Station,
        size: CGSize,
    ) -> some View {
        HStack(spacing: ShoutKitSpacing.large) {
            artwork(playback, station: station, size: NowPlayingLayout.sideBySideArtworkSize(height: size.height))
            VStack(spacing: ShoutKitSpacing.medium) {
                titleBlock(playback: playback, station: station)
                levelMeter(playback)
                transportControls(playback: playback, station: station)
                routePicker
            }
            .frame(maxWidth: .infinity)
        }
        .padding(ShoutKitSpacing.large)
        .frame(minHeight: size.height)
    }

    /// The live level meter (MIT `AudioLevelsUI`), fed by the engine's tap
    /// through ``PlaybackController/audioLevels(bandCount:)``. It meters only
    /// while playing with the scene active. Absent when the engine can't meter
    /// or the listener turned it off; Reduce Motion hides it inside the view.
    ///
    /// A short run of thin bars under the title, on the title's leading edge.
    /// It has been three other things. Centred between two spacers it was an
    /// orphan. Over the transport row, and then the full width of the column,
    /// it sat where a scrubber goes and looked like one: 24 beads from edge to
    /// edge, half of them flat, on a stream that cannot be scrubbed, and a
    /// dashed rule when paused. Short and leading it is a sign of life
    /// belonging to the name above it, and it is not there at all when
    /// nothing is playing: the eyebrow already says "Paused".
    @ViewBuilder
    private func levelMeter(_ playback: PlaybackController) -> some View {
        if playback.supportsAudioLevels, settings?.isVisualizerEnabled ?? true {
            let isPlaying = isPlaying(playback)
            LiveAudioLevelsView(
                isActive: isPlaying,
                showsPeaks: false,
                barSpacing: 2,
                minimumBarHeight: 2,
            ) {
                playback.audioLevels()
            }
            .frame(width: 142, height: 20)
            .foregroundStyle(.tint)
            // Under the title's weight, not level with it, but not so far
            // under that it reads as a placeholder: at half strength it
            // measured 4.7:1, the weakest thing on the sheet.
            .opacity(isPlaying ? 0.72 : 0)
            .animation(.easeOut(duration: 0.25), value: isPlaying)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func artwork(_ playback: PlaybackController, station: Station, size: CGFloat) -> some View {
        HeroArtworkView(
            artworkURL: effectiveArtwork.primaryURL,
            fallbackArtworkURL: effectiveArtwork.fallbackURL,
            size: size,
            isPlaying: isPlaying(playback),
            placeholderSeed: station.name,
        )
    }

    /// 280 pt at most: the artwork pipeline decodes to 840 px, which is this
    /// size on a 3× display (DECISIONS.md, 2026-07-10).
    private func verticalArtworkSize(in size: CGSize) -> CGFloat {
        let widthLimit = size.width - ShoutKitSpacing.large * 2
        let heightLimit = size.height * (dynamicTypeSize.isAccessibilitySize ? 0.25 : 0.4)
        return min(280, max(120, min(widthLimit, heightLimit)))
    }
}
