import CoreGraphics

/// Where each chip goes when chips are laid out like words in a paragraph:
/// left to right at their own width, wrapping when the next one will not fit.
///
/// The arithmetic lives here, apart from the SwiftUI `Layout` that uses it, so
/// it can be tested on the Mac host. The view package cannot be.
///
/// `nonisolated` because this package defaults to the main actor and SwiftUI's
/// `Layout` protocol, which calls this, is not isolated to it.
public nonisolated enum ChipFlow {
    public nonisolated struct Arrangement: Equatable, Sendable {
        /// One frame per chip, in the order the sizes were given, relative to
        /// the container's top leading corner.
        public let frames: [CGRect]
        /// The widest row by the total height.
        public let size: CGSize
    }

    /// - Parameters:
    ///   - sizes: Each chip's size, already limited to `maxWidth` by the caller.
    ///   - maxWidth: The container's width. Infinite puts everything on one row.
    ///   - spacing: The gap between chips in a row.
    ///   - rowSpacing: The gap between rows. Its own value because the two
    ///     gaps answer different questions: the one within a row is how the
    ///     run looks, the one between rows is how much room a chip has to be
    ///     tappable beyond its own edge. Each chip can reach half of it up
    ///     and half of it down before it meets the reach of the row beside it.
    public static func arrange(
        sizes: [CGSize],
        maxWidth: CGFloat,
        spacing: CGFloat,
        rowSpacing: CGFloat,
    ) -> Arrangement {
        var rows: [[Int]] = []
        var rowWidth: CGFloat = 0

        for (index, size) in sizes.enumerated() {
            let widthWithChip = rowWidth + spacing + size.width
            // Half a point of slack, so a width this function reported as its
            // own does not lose a chip to rounding when it is handed back.
            if rows.isEmpty == false, widthWithChip <= maxWidth + 0.5 {
                rows[rows.count - 1].append(index)
                rowWidth = widthWithChip
            } else {
                // A chip always gets a row, even one too narrow for it: the
                // alternative is not drawing it.
                rows.append([index])
                rowWidth = size.width
            }
        }

        return frames(for: rows, sizes: sizes, spacing: spacing, rowSpacing: rowSpacing)
    }

    private static func frames(
        for rows: [[Int]],
        sizes: [CGSize],
        spacing: CGFloat,
        rowSpacing: CGFloat,
    ) -> Arrangement {
        var frames = [CGRect](repeating: .zero, count: sizes.count)
        var top: CGFloat = 0
        var widest: CGFloat = 0

        for row in rows {
            let rowHeight = row.map { sizes[$0].height }.max() ?? 0
            var leading: CGFloat = 0
            for index in row {
                let size = sizes[index]
                // Centered on the row, so a chip that wrapped to two lines
                // does not leave its neighbours hanging from the top edge.
                frames[index] = CGRect(
                    x: leading,
                    y: top + (rowHeight - size.height) / 2,
                    width: size.width,
                    height: size.height,
                )
                leading += size.width + spacing
            }
            widest = max(widest, leading - spacing)
            top += rowHeight + rowSpacing
        }

        return Arrangement(
            frames: frames,
            size: CGSize(width: widest, height: max(top - rowSpacing, 0)),
        )
    }
}
