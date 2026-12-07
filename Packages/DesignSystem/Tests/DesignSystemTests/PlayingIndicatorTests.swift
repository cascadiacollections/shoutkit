@testable import DesignSystem
import Testing
import UIKit

@MainActor
struct PlayingIndicatorTests {
    @Test
    func `bars stand on the bottom edge, side by side, inside the indicator`() {
        let size = PlayingIndicatorLayout.size
        let frames = (0 ..< PlayingIndicatorLayout.barCount).map {
            PlayingIndicatorLayout.barFrame(index: $0, height: PlayingIndicatorLayout.heights.upperBound)
        }
        #expect(frames.map(\.minX) == [0, 5, 10])
        #expect(frames.allSatisfy { $0.maxY == size.height && $0.minY >= 0 })
        #expect(frames.last.map { $0.maxX <= size.width } == true)
    }

    @Test
    func `each bar runs ahead of the one before it`() {
        let offsets = (0 ..< PlayingIndicatorLayout.barCount).map(PlayingIndicatorLayout.timeOffset(forBar:))
        #expect(offsets[0] == 0)
        #expect(offsets[1] > offsets[0])
        #expect(offsets[2] > offsets[1])
        // Still inside one full cycle, so no two bars land in step.
        #expect(offsets[2] < PlayingIndicatorLayout.halfCycle * 2)
    }

    @Test
    func `bars animate only while playing and on screen`() {
        let view = PlayingIndicatorBarsView()
        view.isPaused = false
        // Not in a window yet: nothing to animate.
        #expect(animatedBarCount(in: view) == 0)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.addSubview(view)
        #expect(animatedBarCount(in: view) == PlayingIndicatorLayout.barCount)

        view.isPaused = true
        #expect(animatedBarCount(in: view) == 0)

        view.isPaused = false
        #expect(animatedBarCount(in: view) == PlayingIndicatorLayout.barCount)

        view.removeFromSuperview()
        #expect(animatedBarCount(in: view) == 0)
    }

    private func animatedBarCount(in view: UIView) -> Int {
        (view.layer.sublayers ?? []).count { $0.animationKeys()?.isEmpty == false }
    }
}
