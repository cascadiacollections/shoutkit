import AudioLevels
@testable import AudioLevelsUI
import Foundation
import Testing

struct LevelMotionTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)
    private let easing = AudioLevelsView.Easing(duration: 0.2)

    @Test func `a move starts where the meter was and ends on the target`() {
        var motion = LevelMotion()
        motion.retarget(to: .init(bars: [0.2], caps: [0.4]), at: start, easing: nil)
        motion.retarget(to: .init(bars: [1], caps: [0.8]), at: start, easing: easing)

        #expect(motion.frame(at: start) == .init(bars: [0.2], caps: [0.4]))
        #expect(motion.frame(at: start.addingTimeInterval(0.2)) == .init(bars: [1], caps: [0.8]))
        #expect(motion.frame(at: .distantFuture) == .init(bars: [1], caps: [0.8]))

        // Ease-out: past halfway by the midpoint, and not there yet.
        let midway = motion.frame(at: start.addingTimeInterval(0.1)).bars[0]
        #expect(midway > 0.6)
        #expect(midway < 1)
    }

    @Test func `a frame that lands mid-move continues from where the meter is`() {
        var motion = LevelMotion()
        motion.retarget(to: .init(bars: [1]), at: start, easing: easing)
        let interrupted = start.addingTimeInterval(0.1)
        let shown = motion.frame(at: interrupted)

        motion.retarget(to: .init(bars: [0]), at: interrupted, easing: easing)
        #expect(motion.frame(at: interrupted) == shown)
        #expect(motion.generation == 2)
    }

    @Test func `no easing jumps`() {
        var motion = LevelMotion()
        motion.retarget(to: .init(bars: [0.7]), at: start, easing: nil)
        #expect(motion.frame(at: start) == .init(bars: [0.7]))
        #expect(motion.duration == 0)
    }

    @Test func `a band the previous frame lacked rises from zero`() {
        var motion = LevelMotion()
        motion.retarget(to: .init(bars: [1, 1]), at: start, easing: easing)
        #expect(motion.frame(at: start).bars == [0, 0])
    }
}

struct LevelFrameBuilderTests {
    @Test func `bars follow the display curve and caps hold the peak`() {
        var builder = LevelFrameBuilder(showsPeaks: true, displayExponent: 1)
        #expect(builder.frame(for: AudioLevels(bands: [0.5, 2])) == .init(bars: [0.5, 1], caps: [0.5, 1]))
        // Quieter straight away: bars drop, caps are still held.
        #expect(builder.frame(for: AudioLevels(bands: [0.25, 0.5])) == .init(bars: [0.25, 0.5], caps: [0.5, 1]))
    }

    @Test func `silence drops the caps with the bars`() {
        var builder = LevelFrameBuilder(showsPeaks: true, displayExponent: 1)
        _ = builder.frame(for: AudioLevels(bands: [0.5]))
        #expect(builder.frame(for: .silent(bandCount: 1)) == .init(bars: [0], caps: [0]))
    }

    @Test func `a meter without peaks has no caps`() {
        var builder = LevelFrameBuilder(showsPeaks: false)
        #expect(builder.frame(for: AudioLevels(bands: [1])).caps.isEmpty)
    }
}
