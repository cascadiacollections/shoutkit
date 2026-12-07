import AudioLevels
import SwiftUI

/// An ``AudioLevelsView`` that subscribes to a level stream for itself, and only
/// while it is worth it: `isActive` (typically "playing, and the user wants a
/// meter") and the scene in the foreground. When either stops being true the
/// task ends — which ends the stream, which is the engine's cue to remove its
/// tap — and the bars ease to rest rather than snapping flat.
///
/// ```swift
/// LiveAudioLevelsView(isActive: player.isPlaying) {
///     player.makeLevelStream()   // e.g. an AudioLevelMeter's `levels`
/// }
/// .frame(height: 28)
/// ```
///
/// Hidden entirely under Reduce Motion by default, per the audio levels spec:
/// the meter is decoration, and its motion is the whole of it.
public struct LiveAudioLevelsView: View {
    /// How long bars take to settle when metering stops.
    public static let restEasing = AudioLevelsView.Easing(duration: 0.6)

    private let isActive: Bool
    private let displayBandCount: Int?
    private let style: AudioLevelsView.Style
    private let showsPeaks: Bool
    private let barSpacing: CGFloat
    private let minimumBarHeight: CGFloat
    private let hidesForReducedMotion: Bool
    private let autoGains: Bool
    private let source: () -> AsyncStream<AudioLevels>

    @State private var isResting = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if canImport(UIKit) && !os(watchOS)
        /// Frames go straight to a layer through this, not through view state:
        /// see `LevelMeterLayerView`.
        @State private var surface = LevelMeterSurface()
    #else
        @State private var levels: AudioLevels?
    #endif

    /// - Parameters:
    ///   - displayBandCount: Fold incoming frames to this many bars (see
    ///     ``AudioLevels/resampled(to:)``) — for a compact meter fed by the same
    ///     full-resolution stream. `nil` draws every band.
    ///   - autoGains: Scale frames with ``AutoGain`` so quiet and loud streams
    ///     both fill the meter. On by default.
    ///   - source: Called each time metering starts; must return a fresh stream.
    public init(
        isActive: Bool,
        displayBandCount: Int? = nil,
        style: AudioLevelsView.Style = .mirrored,
        showsPeaks: Bool = true,
        barSpacing: CGFloat = 3,
        minimumBarHeight: CGFloat = 3,
        hidesForReducedMotion: Bool = true,
        autoGains: Bool = true,
        source: @escaping () -> AsyncStream<AudioLevels>,
    ) {
        self.isActive = isActive
        self.displayBandCount = displayBandCount
        self.style = style
        self.showsPeaks = showsPeaks
        self.barSpacing = barSpacing
        self.minimumBarHeight = minimumBarHeight
        self.hidesForReducedMotion = hidesForReducedMotion
        self.autoGains = autoGains
        self.source = source
    }

    public var body: some View {
        if hidesForReducedMotion == false || reduceMotion == false {
            meterView
                .task(id: isMetering) {
                    await meter()
                }
        }
    }

    private var isMetering: Bool {
        isActive && scenePhase == .active
    }

    private var bandCount: Int {
        displayBandCount ?? AudioLevels.defaultBandCount
    }

    #if canImport(UIKit) && !os(watchOS)
        private var meterView: some View {
            LevelMeterLayerRepresentable(
                surface: surface,
                configuration: .init(
                    style: style,
                    showsPeaks: showsPeaks,
                    barSpacing: barSpacing,
                    minimumBarHeight: minimumBarHeight,
                ),
            )
            .accessibilityHidden(true)
        }

        private func show(_ levels: AudioLevels, easing: AudioLevelsView.Easing) {
            surface.show(levels, showsPeaks: showsPeaks, easing: easing)
        }
    #else
        private var meterView: some View {
            AudioLevelsView(
                levels: levels ?? .silent(bandCount: bandCount),
                style: style,
                showsPeaks: showsPeaks,
                barSpacing: barSpacing,
                minimumBarHeight: minimumBarHeight,
                easing: isResting ? Self.restEasing : AudioLevelsView.defaultEasing,
            )
        }

        private func show(_ levels: AudioLevels, easing _: AudioLevelsView.Easing) {
            self.levels = levels
        }
    #endif

    private func meter() async {
        guard isMetering else {
            isResting = true
            show(.silent(bandCount: bandCount), easing: Self.restEasing)
            return
        }
        isResting = false
        // Local, not view state: a write to `@State` on every frame is a view
        // update on every frame.
        var autoGain = AutoGain()
        // Ends when this task is cancelled (`isMetering` flipped, or the view
        // left the hierarchy), which ends the stream.
        for await frame in source() {
            let scaled = autoGains ? autoGain.apply(to: frame) : frame
            show(displayBandCount.map { scaled.resampled(to: $0) } ?? scaled, easing: AudioLevelsView.defaultEasing)
        }
    }
}
