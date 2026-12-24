import CoreGraphics
@testable import SearchFeatureCore
import Testing

struct ChipFlowTests {
    private func chips(_ widths: CGFloat..., height: CGFloat = 30) -> [CGSize] {
        widths.map { CGSize(width: $0, height: height) }
    }

    @Test func `chips keep their own widths and fill a row before wrapping`() {
        let flow = ChipFlow.arrange(sizes: chips(60, 100, 80, 120), maxWidth: 260, spacing: 10, rowSpacing: 10)

        #expect(flow.frames == [
            CGRect(x: 0, y: 0, width: 60, height: 30),
            CGRect(x: 70, y: 0, width: 100, height: 30),
            CGRect(x: 180, y: 0, width: 80, height: 30),
            CGRect(x: 0, y: 40, width: 120, height: 30),
        ])
        #expect(flow.size == CGSize(width: 260, height: 70))
    }

    @Test func `a chip that exactly fills the row does not wrap`() {
        let flow = ChipFlow.arrange(sizes: chips(100, 90), maxWidth: 200, spacing: 10, rowSpacing: 10)

        #expect(flow.frames.map(\.minY) == [0, 0])
        #expect(flow.size == CGSize(width: 200, height: 30))
    }

    @Test func `the width it reports lays out the same way when handed back`() {
        let sizes = chips(61.3, 99.7, 80.1, 120.4, 45.9)
        let first = ChipFlow.arrange(sizes: sizes, maxWidth: 270, spacing: 10, rowSpacing: 10)
        let second = ChipFlow.arrange(sizes: sizes, maxWidth: first.size.width, spacing: 10, rowSpacing: 10)

        #expect(first == second)
    }

    @Test func `a chip wider than the container still gets a row`() {
        let flow = ChipFlow.arrange(sizes: chips(50, 400, 50), maxWidth: 200, spacing: 10, rowSpacing: 10)

        #expect(flow.frames.map(\.minY) == [0, 40, 80])
        #expect(flow.frames.map(\.minX) == [0, 0, 0])
        #expect(flow.size == CGSize(width: 400, height: 110))
    }

    @Test func `a shorter chip is centered on its row`() {
        let sizes = [CGSize(width: 50, height: 30), CGSize(width: 50, height: 50)]
        let flow = ChipFlow.arrange(sizes: sizes, maxWidth: 200, spacing: 10, rowSpacing: 10)

        #expect(flow.frames[0].minY == 10)
        #expect(flow.frames[1].minY == 0)
        #expect(flow.size.height == 50)
    }

    @Test func `rows are spaced by their own gap, not the one between chips`() {
        let flow = ChipFlow.arrange(sizes: chips(100, 100, 100), maxWidth: 210, spacing: 10, rowSpacing: 4)

        #expect(flow.frames.map(\.minX) == [0, 110, 0])
        #expect(flow.frames.map(\.minY) == [0, 0, 34])
        #expect(flow.size == CGSize(width: 210, height: 64))
    }

    /// The numbers the Search screen uses: a chip about 36 pt tall on rows
    /// 8 pt apart repeats every 44 pt, the smallest target worth offering.
    @Test func `chips 36 points tall on rows 8 points apart repeat every 44 points`() {
        let flow = ChipFlow.arrange(sizes: chips(90, 90, 90, height: 36), maxWidth: 100, spacing: 10, rowSpacing: 8)

        #expect(flow.frames.map(\.minY) == [0, 44, 88])
        #expect(flow.size.height == 124)
    }

    /// What the row gap is for. The view lets each chip be tapped half the gap
    /// above and below its own edge, and that only works if no two of those
    /// reaches share a point, including where a wrapped chip makes one row
    /// taller than its neighbours and the short chips beside it are centered.
    @Test func `chips that reach half the row gap above and below never overlap`() {
        // The tall chip is second on its row, and the chip on the next row is
        // wide enough to lie under it. A narrower one would sit beside it and
        // could not overlap even if the row's height were taken from its
        // first chip instead of its tallest.
        let sizes = [
            CGSize(width: 80, height: 36),
            CGSize(width: 90, height: 58),
            CGSize(width: 190, height: 36),
            CGSize(width: 200, height: 80),
            CGSize(width: 60, height: 36),
            CGSize(width: 60, height: 36),
        ]
        let rowSpacing: CGFloat = 8
        let flow = ChipFlow.arrange(sizes: sizes, maxWidth: 200, spacing: 10, rowSpacing: rowSpacing)
        let targets = flow.frames.map { $0.insetBy(dx: 0, dy: -rowSpacing / 2) }

        #expect(targets.allSatisfy { $0.height >= 44 })
        for (index, target) in targets.enumerated() {
            for other in targets[(index + 1)...] {
                // Sharing an edge is fine; sharing area is two chips under one finger.
                let shared = target.intersection(other)
                #expect(shared.isNull || shared.width == 0 || shared.height == 0)
            }
        }
    }

    @Test func `an unbounded width is one row`() {
        let flow = ChipFlow.arrange(sizes: chips(60, 100, 80), maxWidth: .infinity, spacing: 10, rowSpacing: 10)

        #expect(flow.frames.map(\.minY) == [0, 0, 0])
        #expect(flow.size == CGSize(width: 260, height: 30))
    }

    @Test func `no chips take no space`() {
        let flow = ChipFlow.arrange(sizes: [], maxWidth: 200, spacing: 10, rowSpacing: 10)

        #expect(flow.frames.isEmpty)
        #expect(flow.size == .zero)
    }
}
