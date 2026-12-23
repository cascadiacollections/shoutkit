import SwiftUI

/// Where a meter's bars and peak caps go: plain geometry, so the view can draw
/// every band in one pass and tests can check it without a view.
///
/// `nonisolated` because it is arithmetic, and this target defaults to
/// main-actor isolation.
nonisolated enum LevelBarsLayout {
    enum Mark: Sendable, Hashable {
        /// A bar `value` of the height tall, never shorter than `minimumHeight`.
        case bars(minimumHeight: CGFloat)
        /// A cap `height` tall, `value` of the way along. Bands at zero draw nothing.
        case caps(height: CGFloat)
    }

    /// Every capsule as one path.
    ///
    /// Each capsule is the same ten elements whatever its size, and every band
    /// always draws (see ``rects(values:style:mark:spacing:in:)``), so two paths
    /// for the same band count differ only in their points. That is what lets
    /// Core Animation interpolate one into the next.
    static func path(
        values: [CGFloat],
        style: AudioLevelsView.Style,
        mark: Mark,
        spacing: CGFloat,
        in rect: CGRect,
    ) -> CGPath {
        let path = CGMutablePath()
        for band in rects(values: values, style: style, mark: mark, spacing: spacing, in: rect) {
            addCapsule(band, to: path)
        }
        return path
    }

    /// A rounded rectangle with fully round ends, as four lines and four
    /// quarter-circle curves. Not `addRoundedRect`, whose element count is its
    /// own business and changes for a degenerate rectangle.
    private static func addCapsule(_ rect: CGRect, to path: CGMutablePath) {
        let radius = min(rect.width, rect.height) / 2
        // The usual cubic approximation of a quarter circle.
        let control = radius * 0.552_284_75
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control1: CGPoint(x: rect.maxX - radius + control, y: rect.minY),
            control2: CGPoint(x: rect.maxX, y: rect.minY + radius - control),
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control1: CGPoint(x: rect.maxX, y: rect.maxY - radius + control),
            control2: CGPoint(x: rect.maxX - radius + control, y: rect.maxY),
        )
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - radius),
            control1: CGPoint(x: rect.minX + radius - control, y: rect.maxY),
            control2: CGPoint(x: rect.minX, y: rect.maxY - radius + control),
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY),
            control1: CGPoint(x: rect.minX, y: rect.minY + radius - control),
            control2: CGPoint(x: rect.minX + radius - control, y: rect.minY),
        )
        path.closeSubpath()
    }

    /// The capsule each band draws, left to right: equal-width columns
    /// `spacing` apart, bars growing from the baseline (`.bars`) or the center
    /// line (`.mirrored`), and caps that stop at the edge rather than leave
    /// the meter. A cap for a band at zero is an empty rectangle where the cap
    /// would start from, so the count never depends on the levels.
    static func rects(
        values: [CGFloat],
        style: AudioLevelsView.Style,
        mark: Mark,
        spacing: CGFloat,
        in rect: CGRect,
    ) -> [CGRect] {
        guard values.isEmpty == false, rect.height > 0 else { return [] }
        let count = CGFloat(values.count)
        let width = max(0, (rect.width - spacing * (count - 1)) / count)
        guard width > 0 else { return [] }

        var rects: [CGRect] = []
        rects.reserveCapacity(values.count * 2)
        for (band, raw) in values.enumerated() {
            let value = min(1, max(0, raw))
            let minX = rect.minX + CGFloat(band) * (width + spacing)
            switch mark {
            case let .bars(minimumHeight):
                let height = min(rect.height, max(minimumHeight, rect.height * value))
                let minY = switch style {
                case .bars: rect.maxY - height
                case .mirrored: rect.midY - height / 2
                }
                rects.append(CGRect(x: minX, y: minY, width: width, height: height))
            case let .caps(fullHeight):
                let capHeight = value > 0 ? min(fullHeight, rect.height) : 0
                let travel = min(rect.height - capHeight, rect.height * value)
                switch style {
                case .bars:
                    rects.append(CGRect(x: minX, y: rect.maxY - capHeight - travel, width: width, height: capHeight))
                case .mirrored:
                    let center = rect.midY - capHeight / 2
                    rects.append(CGRect(x: minX, y: center - travel / 2, width: width, height: capHeight))
                    rects.append(CGRect(x: minX, y: center + travel / 2, width: width, height: capHeight))
                }
            }
        }
        return rects
    }
}
