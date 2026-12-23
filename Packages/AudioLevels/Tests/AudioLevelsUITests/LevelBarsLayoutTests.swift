@testable import AudioLevelsUI
import CoreGraphics
import Testing

struct LevelBarsLayoutTests {
    private let rect = CGRect(x: 0, y: 0, width: 110, height: 40)

    private func rects(
        _ values: [CGFloat],
        style: AudioLevelsView.Style = .bars,
        mark: LevelBarsLayout.Mark = .bars(minimumHeight: 3),
        spacing: CGFloat = 0,
    ) -> [CGRect] {
        LevelBarsLayout.rects(values: values, style: style, mark: mark, spacing: spacing, in: rect)
    }

    @Test func `bars are equal-width columns, spacing apart, across the whole width`() {
        let bars = rects([0.5, 0.5, 0.5, 0.5], spacing: 10)
        #expect(bars.map(\.minX) == [0, 30, 60, 90])
        #expect(bars.allSatisfy { $0.width == 20 })
        #expect(bars.last?.maxX == rect.maxX)
    }

    @Test func `a bar grows from the baseline in bars style and from the center when mirrored`() {
        #expect(rects([0.5]) == [CGRect(x: 0, y: 20, width: 110, height: 20)])
        #expect(rects([0.5], style: .mirrored) == [CGRect(x: 0, y: 10, width: 110, height: 20)])
    }

    @Test func `a silent band still draws its minimum height, and no level overflows`() {
        #expect(rects([0, -1, 2]).map(\.height) == [3, 3, 40])
    }

    @Test func `caps mirror around the center and stop at the edge`() {
        // A full-scale cap sits at the top edge, not above it.
        #expect(rects([0.5, 1], mark: .caps(height: 2)).map(\.minY) == [18, 0])
        #expect(rects([0.5], style: .mirrored, mark: .caps(height: 2)).map(\.minY) == [9, 29])
    }

    @Test func `caps fit inside a meter shorter than the requested cap height`() {
        let bounds = CGRect(x: 4, y: 6, width: 20, height: 1)
        let bars = LevelBarsLayout.rects(values: [1], style: .bars, mark: .caps(height: 2), spacing: 0, in: bounds)
        let mirrored = LevelBarsLayout.rects(
            values: [1], style: .mirrored, mark: .caps(height: 2), spacing: 0, in: bounds,
        )
        #expect(bars == [bounds])
        #expect(mirrored == [bounds, bounds])
    }

    @Test func `a cap for a silent band is empty, but still there`() {
        let caps = rects([0, 0.5], mark: .caps(height: 2))
        #expect(caps.map(\.height) == [0, 2])
        #expect(rects([0], style: .mirrored, mark: .caps(height: 2)).count == 2)
    }

    @Test func `nothing is drawn without bands or without room`() {
        #expect(rects([]).isEmpty)
        #expect(rects([1, 1], spacing: 200).isEmpty)
    }

    /// Core Animation only interpolates between paths with the same elements,
    /// so the count must depend on the band count and nothing else.
    @Test func `a path has the same elements whatever the levels are`() {
        func elementCount(_ values: [CGFloat], mark: LevelBarsLayout.Mark) -> Int {
            var count = 0
            LevelBarsLayout.path(values: values, style: .mirrored, mark: mark, spacing: 3, in: rect)
                .applyWithBlock { _ in count += 1 }
            return count
        }
        let silent: [CGFloat] = [0, 0, 0]
        let loud: [CGFloat] = [1, 0.4, 0.001]
        let bars = LevelBarsLayout.Mark.bars(minimumHeight: 3)
        let caps = LevelBarsLayout.Mark.caps(height: 2)
        #expect(elementCount(silent, mark: bars) == elementCount(loud, mark: bars))
        #expect(elementCount(silent, mark: caps) == elementCount(loud, mark: caps))
        #expect(elementCount(loud, mark: bars) == 3 * 10)
    }
}
