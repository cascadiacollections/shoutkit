#if canImport(UIKit) && !os(watchOS)
    import AudioLevels
    import SwiftUI
    import UIKit

    /// Where ``LiveAudioLevelsView`` sends frames on UIKit platforms: a plain
    /// object SwiftUI does not observe, so a new frame is a call into a layer
    /// and not a view update.
    final class LevelMeterSurface {
        weak var view: LevelMeterLayerView?
        private var frames = LevelFrameBuilder(showsPeaks: true)

        func show(_ levels: AudioLevels, showsPeaks: Bool, easing: AudioLevelsView.Easing?) {
            frames.showsPeaks = showsPeaks
            view?.show(frames.frame(for: levels), easing: easing)
        }
    }

    /// The meter as two shape layers whose paths Core Animation eases.
    ///
    /// Each new frame sets a path and adds one animation; the render server
    /// interpolates it at the display's rate, and this process does nothing
    /// until the next frame. The SwiftUI versions this replaced on the live
    /// path ran a view update on the main thread for every displayed frame
    /// (DECISIONS.md, 2026-12-06).
    ///
    /// Drawn in the view's tint color, which SwiftUI's `.tint` reaches.
    final class LevelMeterLayerView: UIView {
        struct Configuration: Equatable {
            var style: AudioLevelsView.Style
            var showsPeaks: Bool
            var barSpacing: CGFloat
            var minimumBarHeight: CGFloat
        }

        var configuration = Configuration(style: .mirrored, showsPeaks: true, barSpacing: 3, minimumBarHeight: 3) {
            didSet {
                guard configuration != oldValue else { return }
                apply(current, easing: nil)
            }
        }

        private let barsLayer = CAShapeLayer()
        private let capsLayer = CAShapeLayer()
        private var current = LevelMotion.Frame()
        private var drawnSize = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            capsLayer.opacity = 0.55
            layer.addSublayer(barsLayer)
            layer.addSublayer(capsLayer)
            tintColorDidChange()
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func tintColorDidChange() {
            super.tintColorDidChange()
            barsLayer.fillColor = tintColor.cgColor
            capsLayer.fillColor = tintColor.cgColor
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != drawnSize else { return }
            barsLayer.frame = bounds
            capsLayer.frame = bounds
            apply(current, easing: nil)
        }

        func show(_ frame: LevelMotion.Frame, easing: AudioLevelsView.Easing?) {
            guard frame != current else { return }
            // A different band count is a different path structure, which
            // Core Animation can't interpolate; jump.
            let comparable = frame.bars.count == current.bars.count && frame.caps.count == current.caps.count
            apply(frame, easing: comparable ? easing : nil)
        }

        private func apply(_ frame: LevelMotion.Frame, easing: AudioLevelsView.Easing?) {
            current = frame
            drawnSize = bounds.size
            let capHeight = AudioLevelsView.capHeight(minimumBarHeight: configuration.minimumBarHeight)
            set(
                LevelBarsLayout.path(
                    values: frame.bars,
                    style: configuration.style,
                    mark: .bars(minimumHeight: configuration.minimumBarHeight),
                    spacing: configuration.barSpacing,
                    in: bounds,
                ),
                on: barsLayer,
                easing: easing,
            )
            set(
                LevelBarsLayout.path(
                    values: configuration.showsPeaks ? frame.caps : [],
                    style: configuration.style,
                    mark: .caps(height: capHeight),
                    spacing: configuration.barSpacing,
                    in: bounds,
                ),
                on: capsLayer,
                easing: easing,
            )
        }

        /// Eases from wherever the layer is on screen now, so a frame that
        /// lands mid-move bends the motion instead of restarting it.
        private func set(_ path: CGPath, on layer: CAShapeLayer, easing: AudioLevelsView.Easing?) {
            let onScreen = layer.presentation()?.path ?? layer.path
            layer.removeAnimation(forKey: Self.animationKey)
            layer.path = path
            guard let easing, easing.duration > 0, let onScreen, UIAccessibility.isReduceMotionEnabled == false else {
                return
            }
            let animation = CABasicAnimation(keyPath: "path")
            animation.fromValue = onScreen
            animation.toValue = path
            animation.duration = easing.duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: Self.animationKey)
        }

        private static let animationKey = "levels"
    }

    struct LevelMeterLayerRepresentable: UIViewRepresentable {
        let surface: LevelMeterSurface
        let configuration: LevelMeterLayerView.Configuration

        func makeUIView(context _: Context) -> LevelMeterLayerView {
            let view = LevelMeterLayerView()
            view.configuration = configuration
            surface.view = view
            return view
        }

        func updateUIView(_ view: LevelMeterLayerView, context _: Context) {
            view.configuration = configuration
            surface.view = view
        }
    }
#endif
