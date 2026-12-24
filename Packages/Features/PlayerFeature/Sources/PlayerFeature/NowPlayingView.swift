import AudioLevels
import DesignSystem
import Persistence
import Playback
import PlayerFeatureCore
import RadioDirectory
import SwiftUI

/// Full-screen Now Playing surface: large artwork, live metadata, transport
/// controls, favorite toggle, and AirPlay routing.
public struct NowPlayingView: View {
    @Environment(\.playbackController) private var playback
    // Not `private`: the favorite heart lives in `NowPlayingView+Favorite.swift`.
    @Environment(\.libraryStore) var library
    // Not `private`: read by the sleep-timer controls, which live in
    // `NowPlayingView+SleepTimer.swift`.
    @Environment(\.sleepTimer) var sleepTimer
    // Not `private`: the level meter in `NowPlayingView+Layout.swift` reads it.
    @Environment(\.settingsStore) var settings
    // Not `private`: the favorite glow skips itself when this is on.
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    /// A colour elected from the artwork palette. It only colours the two
    /// confirmation glows now; the controls themselves are white (see `body`).
    ///
    /// Not `private`: the favorite heart glows with it from
    /// `NowPlayingView+Favorite.swift`.
    @State var artworkAccent: Color?

    /// Incremented only when the listener adds a favorite from this screen.
    /// Pow's glow watches this counter rather than `isFavorite`, so removing a
    /// favorite, switching stations, and iCloud sync do not replay it.
    @State var favoriteGlowTrigger = 0

    /// Incremented only when the listener starts a sleep-timer duration.
    /// Countdown ticks, cancel, and the timer firing do not replay it.
    @State var sleepTimerGlowTrigger = 0

    /// Set only when the listener starts a sleep-timer duration. The toast
    /// names the duration because the countdown is easy to miss.
    @State var sleepTimerToastMessage: String?

    /// Identity for the transport row's glass shapes.
    ///
    /// Not `private`: the sleep timer's own glass lives in
    /// `NowPlayingView+SleepTimer.swift`, and a namespace only does anything if
    /// every shape in the cluster shares it.
    @Namespace var transportGlass

    /// The play/pause control's height. It grows with Dynamic Type instead of
    /// staying fixed: it is the primary control on this screen, and a listener
    /// who has turned text up has usually turned it up because targets at the
    /// default size are hard to hit. `.largeTitle` rather than `.body` so it
    /// scales at the rate of the display text it sits under, not body copy.
    @ScaledMetric(relativeTo: .largeTitle) private var playPauseHeight: CGFloat = 64
    @Environment(\.dynamicTypeSize) var dynamicTypeSize

    public init() {}

    public var body: some View {
        ZStack {
            NowPlayingHeroBackdrop(
                artworkURL: effectiveArtwork.primaryURL,
                fallbackArtworkURL: effectiveArtwork.fallbackURL,
                isPlaying: playback.map(isPlaying) ?? false,
                visualizerEnabled: settings?.isVisualizerEnabled ?? true,
                audioLevels: { playback?.audioLevels() ?? AsyncStream { $0.finish() } },
            )

            if let playback, let station = playback.currentStation {
                content(playback: playback, station: station)
            } else {
                ContentUnavailableView("Nothing Playing", systemImage: "dot.radiowaves.left.and.right")
            }
        }
        // The sheet draws its own (`NowPlayingGrabber`), over every state.
        .overlay(alignment: .top) { NowPlayingGrabber { dismiss() } }
        .presentationDragIndicator(.hidden)
        // A stage, not a page. The backdrop is the artwork's own colours, so no
        // single ink reads on all of them: the artwork accent this used to tint
        // the controls with came from the same palette as the wash behind them,
        // and an amber moon on an amber wash was the result. The backdrop is
        // darkened to a ceiling instead (`NowPlayingHeroBackdrop`) and everything
        // on it is white, in both appearances, which holds for white, yellow and
        // black artwork alike.
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .confirmationToast(message: $sleepTimerToastMessage, reduceMotion: reduceMotion)
        .onChange(of: artworkLoadRequest) { _, _ in
            artworkAccent = nil
        }
        .task(id: artworkLoadRequest) {
            let loaded = await ArtworkLoadPolicy.load(artworkLoadRequest) { url in
                await ArtworkLoader.load(url)
            }
            // The store's await isn't cancellation-responsive, so a task
            // cancelled by a URL change still resumes here — without this
            // guard it would overwrite the new URL's accent with the old.
            guard Task.isCancelled == false else { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                artworkAccent = loaded?.accentColor
            }
        }
    }

    var effectiveArtwork: EffectiveArtworkSelection {
        PlayerFeature.effectiveArtworkSelection(
            settings: settings,
            playback: playback,
            station: playback?.currentStation,
        )
    }

    private var artworkLoadRequest: ArtworkLoadRequest {
        ArtworkLoadRequest(
            primaryURL: effectiveArtwork.primaryURL,
            fallbackURL: effectiveArtwork.fallbackURL,
        )
    }

    /// The Apple Music link for the current track, gated on the same privacy
    /// toggle as artwork so opting out of catalog lookups removes the "View in
    /// Apple Music" affordance immediately — not just on the next track — even
    /// though a link was already resolved for what's playing.
    private var appleMusicURL: URL? {
        guard settings?.isAlbumArtEnabled == true else { return nil }
        return playback?.appleMusicURL
    }

    private func content(playback: PlaybackController, station: Station) -> some View {
        GeometryReader { proxy in
            ScrollView {
                switch NowPlayingLayout.choose(
                    width: proxy.size.width,
                    height: proxy.size.height,
                    isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
                    spacing: ShoutKitSpacing.large,
                ) {
                case .sideBySide:
                    compactContent(playback: playback, station: station, size: proxy.size)
                case .vertical:
                    verticalContent(playback: playback, station: station, size: proxy.size)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// Station and track, leading-aligned with an overflow menu on the trailing
    /// edge — the Now Playing convention across Apple's own players. Centered
    /// text with no anchor is fine for one line and starts drifting as soon as a
    /// long station name and a long track title disagree about how many they
    /// need.
    func titleBlock(playback: PlaybackController, station: Station) -> some View {
        HStack(alignment: .top, spacing: ShoutKitSpacing.small) {
            VStack(alignment: .leading, spacing: ShoutKitSpacing.extraSmall) {
                // The state reads first, as an eyebrow: "Live" is what makes
                // this a radio and not a paused file, and under the meter it
                // was the smallest thing on the screen.
                statusBadge(playback)

                Text(station.name)
                    .font(.title2.bold())
                    // A third line at the accessibility sizes, where two hold
                    // about twenty characters.
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)

                Text(trackLine(playback) ?? station.displayGenre)
                    .font(.headline)
                    // Not `.secondary`: at 60% the track line fell under 4.5:1
                    // on the lightest backdrop the scrim allows.
                    .foregroundStyle(.white.opacity(0.8))
                    // A third line at the accessibility sizes, as the name
                    // has: two cut "Title — Artist" at the artist.
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // One element, not two. Split, VoiceOver stops on the station name
            // and again on the track, and the rotor treats them as unrelated
            // headings — but they are one statement ("Live, KEXP, Song —
            // Artist"), and the second line is meaningless without the first.
            .accessibilityElement(children: .combine)

            overflowMenu(playback: playback)
        }
    }

    /// The actions that aren't playback: leaving for Apple Music, and ending the
    /// stream outright.
    ///
    /// Stop used to sit in the transport row beside play/pause, which put a
    /// control that dismisses the whole screen one 8 pt gap from the one people
    /// reach for constantly — and gave a live-radio player a three-button
    /// transport where two of the buttons do overlapping things.
    private func overflowMenu(playback: PlaybackController) -> some View {
        Menu {
            if let appleMusicURL {
                Button("View in Apple Music", systemImage: "music.note") {
                    openURL(appleMusicURL)
                }
            }
            Button("Stop", systemImage: "stop.fill", role: .destructive) {
                playback.stop()
                dismiss()
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.title3)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("More")
    }

    /// The route picker on a glass circle of its own, so it is a control the
    /// size and weight of its neighbours rather than a bare 20 pt glyph.
    var routePicker: some View {
        RoutePickerView(tintColor: .white, activeTintColor: NowPlayingStage.activeRouteTint)
            .frame(width: 44, height: 44)
            .glassControlBackground(in: Circle())
            .accessibilityLabel("AirPlay and output devices")
    }

    /// One line above the station name saying what the stream is doing.
    ///
    /// Every state has a line, including paused, so the name under it does not
    /// move when playback stops. All of them are white: a red error message is
    /// the one colour that disappears on a red backdrop.
    private func statusBadge(_ playback: PlaybackController) -> some View {
        Group {
            switch playback.state {
            case .loading, .buffering:
                Label(playback.isReconnecting ? "Reconnecting" : "Connecting", systemImage: "waveform")
            case .playing:
                Label("Live", systemImage: "dot.radiowaves.left.and.right")
            case let .failed(error):
                // A sentence, so not in capitals like the one-word states.
                Label(error.userMessage, systemImage: "exclamationmark.triangle.fill")
                    .textCase(nil)
            case .paused, .idle:
                Label("Paused", systemImage: "pause.fill")
            }
        }
        .font(.caption.weight(.semibold))
        .textCase(.uppercase)
        // Caption-sized, and in the side-by-side layout near the top of the
        // sheet where the scrim is thinnest: 4.8:1 there at 90%, 4.2:1 at the
        // 80% the track line uses.
        .foregroundStyle(.white.opacity(0.9))
    }

    /// Favorite · play/pause · sleep timer. A live stream has nothing to scrub
    /// and nothing to skip to, so play/pause is the only true transport control
    /// here; it gets the room, flanked by the two things people actually do
    /// while listening.
    ///
    /// The row is a `GlassEffectContainer` so the three controls are one glass
    /// cluster to the system rather than three unrelated ones: they sample the
    /// backdrop together, and — the reason this is here — the sleep timer's menu
    /// flies out of a registered glass shape instead of appearing over it.
    ///
    /// `spacing: 0`, not the row's own spacing. A container merges glass shapes
    /// that fall within `spacing` of each other, and at the 16 pt these controls
    /// sit apart that would fuse a circle, a wide capsule and a capsule into a
    /// single pill. Zero buys the shared rendering context and the morph without
    /// buying a redesign.
    func transportControls(playback: PlaybackController, station: Station) -> some View {
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: ShoutKitSpacing.medium) {
                favoriteButton(station: station)

                playPauseButton(playback)

                sleepTimerButton
            }
        }
    }

    /// A wide capsule rather than the circle this used to be.
    ///
    /// A circle sized for one glyph spends its width budget on the gaps beside
    /// it. Letting the primary control take the whole row between its two
    /// satellites roughly doubles the hit target on the thing people press most,
    /// at no cost to the other two — which are still 44 pt and still where they
    /// were. It is also what the current system players do, so the shape reads
    /// as "the main control" without having to be the largest circle on screen.
    private func playPauseButton(_ playback: PlaybackController) -> some View {
        Button {
            playback.togglePlayPause()
        } label: {
            playPauseIcon(playback)
                .font(.system(size: playPauseHeight * 0.42, weight: .bold))
                // The capsule is white (the screen's tint), so its glyph is the
                // one dark mark on the stage.
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: playPauseHeight)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .glassEffectID(TransportGlassID.playPause, in: transportGlass)
        .accessibilityLabel(transportLabel(playback))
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

    func isPlaying(_ playback: PlaybackController) -> Bool {
        if case .playing = playback.state {
            return true
        }
        return false
    }

    private func trackLine(_ playback: PlaybackController) -> String? {
        guard let track = playback.nowPlaying, let title = track.title else { return nil }
        if let artist = track.artist {
            return "\(title) — \(artist)"
        }
        return title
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

/// The transport row's glass shapes, named rather than spelled as string
/// literals — the sleep timer's is applied from another file, and a typo in a
/// `glassEffectID` fails by quietly doing nothing.
///
/// `nonisolated` is load-bearing. This package builds with
/// `.defaultIsolation(MainActor.self)`, so a bare `enum` here is MainActor-
/// isolated and so is its `Hashable` conformance — and `glassEffectID` takes
/// its ID as `Hashable & Sendable`, which a main-actor-isolated conformance
/// cannot satisfy. Without this the three call sites fail to compile with
/// `[#IsolatedConformances]`, and only in the iOS build: none of the host
/// package tests build this target.
nonisolated enum TransportGlassID: Hashable {
    case favorite
    case playPause
    case sleepTimer
}

#Preview("iPhone SE", traits: .iPhoneSE) {
    NowPlayingView()
        .playbackController(previewPlaybackWithStation())
}

#Preview("iPhone SE · AX3", traits: .iPhoneSE) {
    NowPlayingView()
        .playbackController(previewPlaybackWithStation())
        .dynamicTypeSize(.narrowScreenPreview)
}
