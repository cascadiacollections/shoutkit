import SwiftUI
import UIKit

/// A small animated equalizer that signals a station is currently playing.
public struct PlayingIndicator: View {
    public var color: Color
    public var isAnimating: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    public init(color: Color = .white, isAnimating: Bool = true) {
        self.color = color
        self.isAnimating = isAnimating
    }

    public var body: some View {
        PlayingIndicatorBars(color: UIColor(color), isPaused: isPaused)
            .frame(width: PlayingIndicatorLayout.size.width, height: PlayingIndicatorLayout.size.height)
            .accessibilityHidden(true)
    }

    /// Rest the equalizer whenever the caller isn't playing, Reduce Motion is on,
    /// or the scene isn't foreground-active.
    private var isPaused: Bool {
        !isAnimating || reduceMotion || scenePhase != .active
    }
}

/// The equalizer's geometry and timing, kept apart from the layers so tests
/// can check it.
nonisolated enum PlayingIndicatorLayout {
    static let size = CGSize(width: 16, height: 14)
    static let barCount = 3
    static let barWidth: CGFloat = 3
    static let barSpacing: CGFloat = 2
    static let restingHeight: CGFloat = 6
    static let heights: ClosedRange<CGFloat> = 4 ... 14

    /// One rise, or one fall. A bar's full cycle is twice this.
    static let halfCycle: CFTimeInterval = .pi / 6

    /// How far each bar runs ahead of the one before it, so the three never
    /// move together.
    static func timeOffset(forBar index: Int) -> CFTimeInterval {
        Double(index) * 1.7 / 6
    }

    /// A bar's frame at `height`, standing on the bottom edge.
    static func barFrame(index: Int, height: CGFloat) -> CGRect {
        CGRect(
            x: CGFloat(index) * (barWidth + barSpacing),
            y: size.height - height,
            width: barWidth,
            height: height,
        )
    }
}

/// The bars as layers with repeating Core Animation animations.
///
/// The render server runs those; this process does nothing per frame. The
/// `TimelineView` this replaced re-evaluated SwiftUI about eight times a
/// second for as long as a station played, including behind the Now Playing
/// sheet where nobody could see it (DECISIONS.md, 2026-12-06).
private struct PlayingIndicatorBars: UIViewRepresentable {
    let color: UIColor
    let isPaused: Bool

    func makeUIView(context _: Context) -> PlayingIndicatorBarsView {
        let view = PlayingIndicatorBarsView()
        view.barColor = color
        view.isPaused = isPaused
        return view
    }

    func updateUIView(_ view: PlayingIndicatorBarsView, context _: Context) {
        view.barColor = color
        view.isPaused = isPaused
    }
}

final class PlayingIndicatorBarsView: UIView {
    var barColor = UIColor.white {
        didSet {
            guard barColor != oldValue else { return }
            applyColor()
        }
    }

    var isPaused = true {
        didSet {
            guard isPaused != oldValue else { return }
            updateAnimations()
        }
    }

    private let bars: [CALayer] = (0 ..< PlayingIndicatorLayout.barCount).map { _ in CALayer() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        for (index, bar) in bars.enumerated() {
            // Anchored at the bottom, so changing the height grows the bar upward.
            bar.anchorPoint = CGPoint(x: 0.5, y: 1)
            bar.cornerRadius = PlayingIndicatorLayout.barWidth / 2
            bar.cornerCurve = .continuous
            let rest = PlayingIndicatorLayout.barFrame(index: index, height: PlayingIndicatorLayout.restingHeight)
            bar.bounds = CGRect(origin: .zero, size: rest.size)
            bar.position = CGPoint(x: rest.midX, y: rest.maxY)
            layer.addSublayer(bar)
        }
        applyColor()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        PlayingIndicatorLayout.size
    }

    /// Core Animation drops a layer's animations when its view leaves the
    /// window or the app goes to the background, so put them back whenever
    /// the view is on screen again.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAnimations()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        applyColor()
    }

    private func applyColor() {
        let color = barColor.resolvedColor(with: traitCollection).cgColor
        for bar in bars {
            bar.backgroundColor = color
        }
    }

    private func updateAnimations() {
        for (index, bar) in bars.enumerated() {
            guard isPaused == false, window != nil else {
                bar.removeAnimation(forKey: Self.animationKey)
                continue
            }
            guard bar.animation(forKey: Self.animationKey) == nil else { continue }
            let animation = CABasicAnimation(keyPath: "bounds.size.height")
            animation.fromValue = PlayingIndicatorLayout.heights.lowerBound
            animation.toValue = PlayingIndicatorLayout.heights.upperBound
            animation.duration = PlayingIndicatorLayout.halfCycle
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.timeOffset = PlayingIndicatorLayout.timeOffset(forBar: index)
            animation.isRemovedOnCompletion = false
            bar.add(animation, forKey: Self.animationKey)
        }
    }

    private static let animationKey = "equalize"
}

#Preview {
    PlayingIndicator(color: .accentColor)
        .padding()
}
