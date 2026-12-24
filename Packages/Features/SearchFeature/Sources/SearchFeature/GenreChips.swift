import DesignSystem
import RadioDirectory
import SearchFeatureCore
import SwiftUI

/// A wrapping run of genre chips, with the browsed one held selected so the
/// results below are attributable to a tap you can see you made.
struct GenreChips: View {
    let genres: [DisplayGenre]
    let selected: Genre?
    /// "More Genres" or "Fewer Genres", drawn as the last item of the run.
    /// Nil when there is nothing further to show or put away.
    var disclosure: GenreDisclosure?
    let onSelect: (DisplayGenre) -> Void

    /// Identity for the one prominent chip, so the selection can travel.
    @Namespace private var chipGlass

    /// The run is a `GlassEffectContainer` so the chips are one piece of glass
    /// to the system rather than a dozen unrelated ones. That is what lets the
    /// selected chip's glass *move* to the chip you tapped instead of one
    /// fading out while another fades in — see `glassButton(_:)`.
    ///
    /// `spacing: 0`, not the layout's own `ShoutKitSpacing.small`. A container
    /// merges glass shapes that fall within `spacing` of each other, and these
    /// chips sit 10 pt apart in a row and 8 pt apart between rows: at the
    /// layout's own spacing they would fuse into one bar. Same call, and the
    /// same reason, as the Now Playing transport row.
    ///
    /// The disclosure is in the run, after the last genre, because that is
    /// where a list says there is more of it. It is not glass, so the container
    /// has nothing of it to merge or to move (`GenreDisclosureButton`).
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ChipFlowLayout(spacing: ShoutKitSpacing.small, rowSpacing: ChipMetrics.rowSpacing) {
                ForEach(genres) { genre in
                    chip(genre)
                }
                if let disclosure {
                    GenreDisclosureButton(disclosure: disclosure)
                }
            }
        }
        // Without this the glass arrives at the new chip instantly and there is
        // nothing to see. The morph is the point, so it gets an explicit curve
        // rather than inheriting whatever the caller happens to be animating.
        .animation(.smooth(duration: 0.3), value: selected)
    }

    /// A chip is its glass button plus the reach above and below it that makes
    /// it a 44 pt target (`chipTouchTarget`). The selected trait goes on the
    /// button, inside that, so it lands on the one element VoiceOver reads.
    private func chip(_ genre: DisplayGenre) -> some View {
        glassButton(genre)
            .accessibilityAddTraits(genre.genre == selected ? .isSelected : [])
            .chipTouchTarget { onSelect(genre) }
    }

    /// Two branches rather than one style value: `ButtonStyle` has no type-erased
    /// box, so the choice has to be made in the view tree.
    @ViewBuilder
    private func glassButton(_ genre: DisplayGenre) -> some View {
        // No `maxWidth: .infinity` and no line limit. The chips used to share
        // three equal columns, which cut "Entretenimiento" and "Adult
        // Contemporary" off mid-word; each is now as wide as its own text, and
        // `ChipFlowLayout` only ever proposes less than that when the text is
        // wider than the screen, where wrapping is the better failure. The
        // minimum width keeps "Pop" from becoming a target too narrow to hit.
        // The minimum height is a floor under the label, not a height: it
        // brings a one-line chip to about 36 pt and lets a wrapped or
        // accessibility-size one be as tall as its text.
        let label = Text(genre.label)
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .frame(minWidth: 32, minHeight: ChipMetrics.labelMinHeight)

        if genre.genre == selected {
            Button { onSelect(genre) } label: { label }
                .buttonStyle(.glassProminent)
                // Exactly one chip carries this at a time, which is the whole
                // mechanism: when `selected` changes the same glass identity
                // turns up at a different place in the run, so the container
                // moves the glass there rather than drawing a second one. A
                // bare literal because it appears once — an ID that has one
                // call site cannot disagree with itself.
                .glassEffectID("genre-selection", in: chipGlass)
        } else {
            Button { onSelect(genre) } label: { label }
                .buttonStyle(.glass)
                // A glass button's label is the tint by default, and with
                // sixteen of them, the filter control and "More Genres" all
                // tinted, nothing on the screen was the selected thing. The
                // tint now marks what is chosen or acts; a chip that is merely
                // on offer is label-coloured. `Color.primary` rather than the
                // hierarchical `.primary`, which means "the first level of
                // whatever the foreground already is" and inside a tinted
                // button could resolve to the tint it is here to replace.
                .foregroundStyle(Color.primary)
        }
    }
}

/// Lays chips out like words in a paragraph: each at its own width, wrapping to
/// a new row when the next one will not fit.
///
/// A `LazyVGrid` cannot do this. Its columns are a fixed width, so a chip is
/// either padded out to the widest label or truncated to the narrowest, and at
/// `.adaptive(minimum: 110)` it was the second. The arithmetic is
/// `ChipFlow.arrange` in `SearchFeatureCore`, where the host tests can reach it.
///
/// `nonisolated` because `Layout` is: this package defaults to the main actor,
/// and SwiftUI does not promise to ask for a size there.
nonisolated struct ChipFlowLayout: Layout {
    /// The gap between chips in a row.
    let spacing: CGFloat
    /// The gap between rows, which is also the room a chip's target has to
    /// reach past its edge (`ChipMetrics.targetOutset`).
    let rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let flow = arrangement(width: proposal.width, subviews: subviews)
        // The proposed width when there is one, not the widest row: the size
        // handed back to `placeSubviews` is then the width these rows were
        // broken at, and the second pass cannot break them differently.
        guard let width = proposal.width, width.isFinite else { return flow.size }
        return CGSize(width: width, height: flow.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let flow = arrangement(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, flow.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size),
            )
        }
    }

    /// `width` is nil or infinite when a parent asks for the ideal size; the
    /// answer then is every chip on one row.
    private func arrangement(width: CGFloat?, subviews: Subviews) -> ChipFlow.Arrangement {
        let maxWidth = width.flatMap { $0.isFinite ? $0 : nil } ?? .infinity
        let sizes = subviews.map { subview -> CGSize in
            let ideal = subview.sizeThatFits(.unspecified)
            guard ideal.width > maxWidth else { return ideal }
            // Wider than the whole container: give it the container's width
            // and let the label wrap to as many lines as it needs.
            return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        }
        return ChipFlow.arrange(sizes: sizes, maxWidth: maxWidth, spacing: spacing, rowSpacing: rowSpacing)
    }
}
