import AudioLevels
import SwiftUI

/// Bars for an ``AudioLevels`` frame, drawn in the current foreground style.
///
/// Data-driven: give it the newest frame and it animates toward it. Where the
/// frames come from — an ``AudioLevelMeter`` on your engine's tap, a test, a
/// preview — is the caller's business.
///
/// ```swift
/// AudioLevelsView(levels: frame, style: .mirrored)
///     .frame(height: 28)
///     .foregroundStyle(.tint)
/// ```
///
/// Decorative by default (hidden from accessibility), because a meter repeats
/// what a "playing" indicator already says. With Reduce Motion on it still
/// draws, but jumps between frames instead of easing.
public struct AudioLevelsView: View {
    public enum Style: Sendable, Hashable {
        /// Bars grow up from a baseline.
        case bars
        /// Bars grow out from a center line, both ways — a broadcast meter.
        case mirrored
    }

    /// How long the meter takes to ease out from one frame to the next.
    public nonisolated struct Easing: Sendable, Equatable {
        public var duration: TimeInterval

        public init(duration: TimeInterval) {
            self.duration = duration
        }
    }

    /// Tap engines on Apple platforms deliver about ten frames a second; easing
    /// each change over slightly longer than that interval turns steps into
    /// motion.
    public static let defaultEasing = Easing(duration: 0.12)

    /// How often the meter redraws while it is moving. Thirty frames a second
    /// reads as smooth for bars this size; the display's own rate (up to 120)
    /// cost four times the main-thread work for no visible gain.
    public static let frameInterval: TimeInterval = 1.0 / 30

    /// Bars are drawn at `level ^ displayExponent` of the available height. Real
    /// stations land mostly between 0.1 and 0.4 per band, which drawn linearly
    /// is a few points of bar — a dotted line, not a meter. 0.6 lifts that range
    /// to roughly a quarter to a half of full height and leaves silence at zero
    /// and full scale at full. Display only: the analysis and its golden
    /// vectors are unaffected (docs/audio-levels-spec.md, "Drawing").
    public nonisolated static let defaultDisplayExponent: Float = 0.6

    private let levels: AudioLevels
    private let style: Style
    private let showsPeaks: Bool
    private let barSpacing: CGFloat
    private let minimumBarHeight: CGFloat
    private let easing: Easing?
    private let displayExponent: Float

    @State private var frames: LevelFrameBuilder
    @State private var motion = LevelMotion()
    @State private var isSettled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        levels: AudioLevels,
        style: Style = .mirrored,
        showsPeaks: Bool = true,
        barSpacing: CGFloat = 3,
        minimumBarHeight: CGFloat = 3,
        easing: Easing? = defaultEasing,
        displayExponent: Float = defaultDisplayExponent,
    ) {
        self.levels = levels
        self.style = style
        self.showsPeaks = showsPeaks
        self.barSpacing = barSpacing
        self.minimumBarHeight = minimumBarHeight
        self.easing = easing
        self.displayExponent = displayExponent
        _frames = State(initialValue: LevelFrameBuilder(showsPeaks: showsPeaks, displayExponent: displayExponent))
    }

    public var body: some View {
        // One canvas on its own timeline, not a view per capsule animated by
        // SwiftUI: see `LevelMotion` for what that cost. (`LiveAudioLevelsView`
        // goes further where it can, and draws with Core Animation.) The timeline stops
        // once the bars reach the newest frame, so a paused or silent meter
        // schedules nothing.
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: isSettled)) { timeline in
            let frame = motion.frame(at: isSettled ? .distantFuture : timeline.date)
            Canvas { context, size in
                draw(frame, in: CGRect(origin: .zero, size: size), context: context)
            }
        }
        .onChange(of: levels, initial: true) { _, newLevels in
            frames.showsPeaks = showsPeaks
            frames.displayExponent = displayExponent
            let target = frames.frame(for: newLevels)
            guard target != motion.target else { return }
            motion.retarget(to: target, at: .now, easing: reduceMotion ? nil : easing)
            isSettled = false
        }
        .task(id: motion.generation) {
            // Stop the timeline when this move is over. A newer frame restarts
            // the task, so during playback this never fires.
            guard isSettled == false else { return }
            try? await Task.sleep(for: .seconds(motion.duration + Self.frameInterval))
            guard Task.isCancelled == false else { return }
            isSettled = true
        }
        .accessibilityHidden(true)
    }

    private func draw(_ frame: LevelMotion.Frame, in rect: CGRect, context: GraphicsContext) {
        let bars = LevelBarsLayout.path(
            values: frame.bars,
            style: style,
            mark: .bars(minimumHeight: minimumBarHeight),
            spacing: barSpacing,
            in: rect,
        )
        context.fill(Path(bars), with: .foreground)
        guard showsPeaks else { return }
        let caps = LevelBarsLayout.path(
            values: frame.caps,
            style: style,
            mark: .caps(height: capHeight),
            spacing: barSpacing,
            in: rect,
        )
        var capContext = context
        capContext.opacity = 0.55
        capContext.fill(Path(caps), with: .foreground)
    }

    private var capHeight: CGFloat {
        Self.capHeight(minimumBarHeight: minimumBarHeight)
    }

    static func capHeight(minimumBarHeight: CGFloat) -> CGFloat {
        max(1.5, minimumBarHeight * 0.6)
    }
}

#Preview("Mirrored with peaks") {
    AudioLevelsView(levels: AudioLevels(bands: (0 ..< 24).map { Float(abs(sin(Double($0) / 3))) * 0.8 }))
        .frame(width: 260, height: 32)
        .foregroundStyle(.tint)
        .padding()
}

#Preview("Bars") {
    AudioLevelsView(
        levels: AudioLevels(bands: (0 ..< 24).map { Float($0) / 24 }),
        style: .bars,
    )
    .frame(width: 260, height: 32)
    .padding()
}
