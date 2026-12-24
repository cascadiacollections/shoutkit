import AudioLevelsUI
import DesignSystem
import Persistence
import Playback
import PlayerFeatureCore
import RadioDirectory
import SwiftData
import SwiftUI

/// Compact glass now-playing bar designed to sit in the tab bar bottom accessory.
/// Tapping the bar (outside the controls) expands the full Now Playing screen.
/// The accessory stays attached when nothing is playing (detaching it resets the
/// TabView's structural identity), and what it shows then is the last station
/// played, one tap from playing again — see ``resumeBar(playback:station:)``.
///
/// One control, not two. The bar also carried a favorite heart, which put a
/// 44 pt target for a rarely-urgent action next to the one control people reach
/// for constantly, inside an accessory only as tall as a row — and duplicated
/// the heart that Now Playing is one tap away with. Favoriting lives in Now
/// Playing and in each station's context menu; this bar is transport only.
public struct MiniPlayerView: View {
    @Environment(\.playbackController) private var playback
    @Environment(\.settingsStore) private var settings
    /// `.inline` when the tab bar has minimised and the bar is squeezed between
    /// the two tab buttons, about half its usual width.
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The newest play, and only that row: the bar needs one station, not the
    /// history.
    @Query(MiniPlayerView.latestRecent) private var latestRecents: [RecentStation]

    /// The most recent play, whether or not the listener has since removed
    /// that station from Listen Now's shelf. That removal hides a tile on one
    /// screen and is not "forget I played this" (DECISIONS.md, 2026-08-13):
    /// the record still feeds Favorites' Recently Played, CarPlay and the
    /// widget, and this bar says "Last played", which it was.
    private static var latestRecent: FetchDescriptor<RecentStation> {
        var descriptor = FetchDescriptor<RecentStation>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)],
        )
        descriptor.fetchLimit = 1
        return descriptor
    }

    private let onExpand: () -> Void

    public init(onExpand: @escaping () -> Void) {
        self.onExpand = onExpand
    }

    public var body: some View {
        Group {
            if let playback, let station = playback.currentStation {
                content(playback: playback, station: station)
            } else if let playback, let recent = latestRecents.first {
                resumeBar(playback: playback, station: recent.station)
            } else {
                idlePlaceholder
            }
        }
        // The tab bar accessory is a fixed height the system owns, so text that
        // keeps scaling into the accessibility sizes doesn't wrap or grow the
        // bar — it is clipped. On an iPhone SE at AX3 the second line was cut
        // in half and the station name reduced to its first word. Capped at the
        // largest standard size, the tab bar's own treatment of its labels;
        // the full name and track are one tap away in Now Playing, which
        // scales without limit, and VoiceOver reads the bar regardless.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var idlePlaceholder: some View {
        HStack(spacing: ShoutKitSpacing.small) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .foregroundStyle(.secondary)

            Text("Not Playing")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShoutKitSpacing.medium)
        .padding(.vertical, ShoutKitSpacing.extraSmall)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Not playing")
    }

    /// Nothing is loaded, but something was played before: offer it back.
    ///
    /// This bar is on every tab, so it is the shortest path there is to the
    /// station a listener came for. It used to read "Not Playing" and do
    /// nothing, which spent the most reachable strip on the screen on a status
    /// nobody needed to be told. The whole bar is the button; there is no
    /// Now Playing to open until a station is loaded.
    private func resumeBar(playback: PlaybackController, station: Station) -> some View {
        Button {
            playback.play(station)
        } label: {
            HStack(spacing: ShoutKitSpacing.small) {
                StationArtworkView(
                    artworkURL: station.artworkURL,
                    size: 40,
                    cornerRadius: ShoutKitRadius.small,
                    placeholderSeed: station.name,
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(station.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(String(localized: "Last played", bundle: .module))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: ShoutKitSpacing.small)

                // A filled disc, not a bare glyph: this is the one-tap way
                // back to a station, and a 16 pt triangle was the smallest
                // primary control in the app, smaller than the tab icons
                // under it. The triangle is cut out of the disc, so it takes
                // the bar's colour and reads in either appearance.
                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(.tint)
                    .frame(width: 44, height: 44)
            }
            .padding(.horizontal, ShoutKitSpacing.small)
            .padding(.vertical, ShoutKitSpacing.extraSmall)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Play \(station.name)", bundle: .module))
        .accessibilityHint(String(localized: "Last played station", bundle: .module))
    }

    @ViewBuilder
    private func content(playback: PlaybackController, station: Station) -> some View {
        let artworkSelection = effectiveArtworkSelection(
            settings: settings,
            playback: playback,
            station: station,
        )
        HStack(spacing: ShoutKitSpacing.small) {
            StationArtworkView(
                artworkURL: artworkSelection.primaryURL,
                fallbackArtworkURL: artworkSelection.fallbackURL,
                size: 40,
                cornerRadius: ShoutKitRadius.small,
                // Only where the level meter is not drawn. Beside the meter
                // the equalizer on the artwork said "playing" a second time,
                // 12 pt from the first, and covered the logo to do it.
                isPlaying: showsLevelMeter(playback) == false && isPlaying(playback),
                placeholderSeed: station.name,
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(station.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(secondaryLine(playback))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            // Read as one statement. The second line is the track, the
            // connecting state, or an error message — none of which mean
            // anything announced on its own, several rotor stops away from the
            // station they belong to.
            .accessibilityElement(children: .combine)

            Spacer(minLength: ShoutKitSpacing.small)

            levelMeter(playback)

            Button {
                playback.togglePlayPause()
            } label: {
                playPauseIcon(playback)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(transportLabel(playback))
        }
        .padding(.horizontal, ShoutKitSpacing.small)
        .padding(.vertical, ShoutKitSpacing.extraSmall)
        .contentShape(Rectangle())
        .onTapGesture(perform: onExpand)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open Now Playing", onExpand)
    }

    /// Whether the meter is on screen. One answer for the meter and for the
    /// artwork's playing mark, so exactly one of them says "playing": with
    /// Reduce Motion on (`LiveAudioLevelsView` draws nothing), the visualizer
    /// off, or an engine that cannot meter, the artwork's mark comes back.
    private func showsLevelMeter(_ playback: PlaybackController) -> Bool {
        placement != .inline
            && playback.supportsAudioLevels
            && (settings?.isVisualizerEnabled ?? true)
            && reduceMotion == false
    }

    /// Five bars folded from the same 24-band stream Now Playing uses, so both
    /// move together (docs/audio-levels-spec.md, "Compact meters").
    ///
    /// Left out when the bar is inline: there the meter and the button together
    /// took more of the row than the station name, which was cut to "KEX…".
    /// The artwork's own playing indicator still says audio is running.
    @ViewBuilder
    private func levelMeter(_ playback: PlaybackController) -> some View {
        if showsLevelMeter(playback) {
            LiveAudioLevelsView(
                isActive: isPlaying(playback),
                displayBandCount: 5,
                showsPeaks: false,
                barSpacing: 2,
                minimumBarHeight: 2,
            ) {
                playback.audioLevels()
            }
            .frame(width: 22, height: 16)
            .foregroundStyle(.tint)
        }
    }

    @ViewBuilder
    private func playPauseIcon(_ playback: PlaybackController) -> some View {
        switch playback.state {
        case .loading, .buffering:
            Image(systemName: "xmark")
        case .playing:
            Image(systemName: "pause.fill")
        case .failed:
            Image(systemName: "arrow.clockwise")
        default:
            Image(systemName: "play.fill")
        }
    }

    private func isPlaying(_ playback: PlaybackController) -> Bool {
        if case .playing = playback.state {
            return true
        }
        return false
    }

    private func secondaryLine(_ playback: PlaybackController) -> String {
        switch playback.state {
        case .loading, .buffering:
            return playback.isReconnecting ? "Reconnecting…" : "Connecting…"
        case let .failed(error):
            return error.shortUserMessage
        default:
            if let track = playback.nowPlaying, let title = track.title {
                if let artist = track.artist {
                    return "\(title) — \(artist)"
                }
                return title
            }
            return playback.currentStation?.displayGenre ?? "Live radio"
        }
    }

    private func transportLabel(_ playback: PlaybackController) -> String {
        switch playback.state {
        case .loading, .buffering:
            "Cancel connection"
        case .playing:
            "Pause"
        case .failed(.audioServicesReset):
            "Resume"
        case .failed:
            "Retry"
        case .paused, .idle:
            "Play"
        }
    }
}

#Preview("iPhone SE", traits: .iPhoneSE) {
    VStack {
        Spacer()
        MiniPlayerView(onExpand: {})
            .playbackController(previewPlaybackWithStation())
    }
    .tint(.shoutKitAccent)
}

#Preview("iPhone SE · AX3", traits: .iPhoneSE) {
    VStack {
        Spacer()
        MiniPlayerView(onExpand: {})
            .playbackController(previewPlaybackWithStation())
    }
    .dynamicTypeSize(.narrowScreenPreview)
    .tint(.shoutKitAccent)
}
