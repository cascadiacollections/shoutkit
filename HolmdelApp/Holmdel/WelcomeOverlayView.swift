import DesignSystem
import SwiftUI

/// One-time first-run overlay — not an onboarding carousel. A single screen
/// stating the app's core promise, shown once via `hasCompletedFirstRun`.
///
/// The genre chips are part of that same screen, and all six are on it at once:
/// a grid rather than a sideways scroller, because the two chips past the edge
/// of the old row gave no sign they were there. The message sits in the upper
/// part of the screen and the choices sit directly above Get Started, where a
/// thumb already is. Get Started is always the way through. Leaving the
/// selection empty keeps today's popular stations.
struct WelcomeOverlayView: View {
    let onContinue: (FirstRunGenre?) -> Void

    private let preselected: FirstRunGenre?
    @State private var selection: FirstRunGenre?
    /// A tap owns the selection after this. A welcome link that arrives later
    /// must not overwrite a chip the listener already chose.
    @State private var didEditSelection = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The most room the screen's one column takes. Wider than any phone is
    /// wide and taller than any phone is tall, so a phone fills its screen and
    /// pins Get Started to the bottom, while an iPad gets the same composition
    /// centred instead of chips stretched across the display and several
    /// hundred points of nothing between the message and the choices.
    private static let columnSize = CGSize(width: 480, height: 900)

    /// Floor for a control's label. Get Started gets 6 pt of vertical padding
    /// a side from `.glassProminent`, and a chip adds the same itself
    /// (`chipPadding`), which puts both at about 50 pt, clear of the 44 pt
    /// minimum.
    private static let controlLabelHeight: CGFloat = 38

    init(
        preselected: FirstRunGenre? = nil,
        onContinue: @escaping (FirstRunGenre?) -> Void,
    ) {
        self.preselected = preselected
        self.onContinue = onContinue
        _selection = State(initialValue: preselected)
    }

    var body: some View {
        scrollingContent
            .safeAreaInset(edge: .bottom, spacing: 0) {
                continueButton
            }
            .frame(maxWidth: Self.columnSize.width, maxHeight: columnHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { background }
            // The surface is the same deep blue with white type in both
            // appearances, so the glass on it has to take its dark rendering
            // in both. Left to follow the system, a light-appearance chip is
            // pale glass with a white label on it.
            .environment(\.colorScheme, .dark)
            .onChange(of: preselected) { _, newValue in
                guard didEditSelection == false else { return }
                selection = newValue
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }

    /// No height limit at the accessibility sizes. The column scrolls there,
    /// and a scroll view shorter than the screen would cut the text off in
    /// mid-air on an iPad.
    private var columnHeight: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? .infinity : Self.columnSize.height
    }

    private var background: some View {
        LinearGradient(
            colors: [WelcomePalette.top, WelcomePalette.bottom],
            startPoint: .top,
            endPoint: .bottom,
        )
        .ignoresSafeArea()
    }

    /// The two spacers share whatever height is left, which centres the
    /// message in the space above the chips and keeps the chips at the bottom.
    /// At large text sizes nothing is left to share and the column scrolls;
    /// Get Started is outside the scroll view, so it is never pushed off.
    private var scrollingContent: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: ShoutKitSpacing.large)
                    header
                    Spacer(minLength: ShoutKitSpacing.extraLarge)
                    genrePicker
                }
                .padding(.horizontal, ShoutKitSpacing.large)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var header: some View {
        VStack(spacing: ShoutKitSpacing.large) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityHidden(true)

            VStack(spacing: ShoutKitSpacing.small) {
                Text("Welcome to ShoutKit")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                Text("Everything works without an account. Tap a station to start listening.")
                    .font(.body)
                    .foregroundStyle(WelcomePalette.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// One `GlassEffectContainer` for the six chips, the way Search's genre
    /// chips are built. `spacing: 0` for the same reason as there: a container
    /// merges glass that falls within `spacing`, and these chips sit 10 pt
    /// apart, so the grid's own spacing would fuse a row of them into a bar.
    private var genrePicker: some View {
        VStack(alignment: .leading, spacing: ShoutKitSpacing.small) {
            Text("Pick a genre")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WelcomePalette.secondaryText)
                .accessibilityAddTraits(.isHeader)

            GlassEffectContainer(spacing: 0) {
                GenreChipGrid(spacing: ShoutKitSpacing.small) {
                    ForEach(FirstRunGenre.allCases) { genre in
                        genreChip(genre)
                    }
                }
            }
            // The ring eases from one chip to the next.
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: selection)
        }
    }

    private var continueButton: some View {
        Button {
            onContinue(selection)
        } label: {
            Text("Get Started")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: Self.controlLabelHeight)
        }
        .buttonStyle(.glassProminent)
        .tint(.white)
        .foregroundStyle(WelcomePalette.ink)
        .padding(.horizontal, ShoutKitSpacing.large)
        .padding(.vertical, ShoutKitSpacing.medium)
        .background { continueButtonBacking }
    }

    /// At the accessibility sizes the column scrolls under Get Started, and
    /// the chips showed through either side of its label. This is the
    /// gradient's own deep end, faded in from the top, so what scrolls under
    /// the button goes out before it gets there. Absent at the standard
    /// sizes, where nothing scrolls and it would only flatten the gradient.
    @ViewBuilder
    private var continueButtonBacking: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [WelcomePalette.bottom.opacity(0), WelcomePalette.bottom],
                    startPoint: .top,
                    endPoint: .bottom,
                )
                .frame(height: ShoutKitSpacing.extraLarge)
                WelcomePalette.bottom
            }
            // The fade is all above the button's own padding, so a chip is
            // gone before that padding begins. Ending the fade inside the
            // button left a chip's rim a point above Get Started at AX3.
            .padding(.top, -ShoutKitSpacing.extraLarge)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }

    /// Every chip is the same clear glass with a white label; the chosen one
    /// gets a solid ring, a checkmark and a faint lift of white inside it.
    ///
    /// It used to turn solid white with dark ink, exactly as Get Started is,
    /// so the bottom of the screen read as two buttons of equal rank, one of
    /// them a state. Solid white now means one thing here: the way through.
    /// The ring and the checkmark are changes of shape, so the choice does
    /// not rest on brightness: with the ring and a stronger lift alone, the
    /// chosen chip's fill was 1.4:1 against its neighbours' and its label the
    /// least legible on the screen. The faint ring on the others gives a chip
    /// an edge its glass alone did not (1.5:1 against the gradient).
    private func genreChip(_ genre: FirstRunGenre) -> some View {
        let isSelected = selection == genre
        return Button {
            toggle(genre)
        } label: {
            // The chip is sized by its name alone and the label is laid over
            // it. With the checkmark in the size, the chosen chip was 18 pt
            // wider than the same chip not chosen, the grid counts its columns
            // from the widest chip, and choosing "Christmas" on a phone took
            // the grid from three across to two, under the finger.
            chipName(genre)
                .hidden()
                .padding(.horizontal, Self.chipPadding.width)
                .frame(
                    maxWidth: .infinity,
                    minHeight: Self.controlLabelHeight + Self.chipPadding.height * 2,
                )
                .overlay { chipLabel(genre, isSelected: isSelected) }
                .background {
                    Capsule().fill(Color.white.opacity(isSelected ? Self.selectedChipLift : 0))
                }
                .overlay {
                    Capsule().strokeBorder(
                        Color.white.opacity(isSelected ? 1 : 0.35),
                        lineWidth: isSelected ? 2 : 1,
                    )
                }
                .contentShape(Capsule())
                // The glass is put on by hand rather than by the `.glass`
                // button style, because the ring has to be drawn over it. An
                // overlay on a styled button is composited under the style's
                // glass: the ring did not show at all and the lift showed
                // through it as a blur.
                .glassEffect(.regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(Text(verbatim: genre.directoryTag))
        .accessibilityIdentifier(genreChipIdentifier(genre))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func chipName(_ genre: FirstRunGenre) -> some View {
        Text(verbatim: genre.directoryTag)
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
    }

    /// The name, with a checkmark before it when chosen. Given the chip's
    /// width, not asked for its own: where the two do not fit, the name
    /// shrinks a little and the chip stays the size it was.
    private func chipLabel(_ genre: FirstRunGenre, isSelected: Bool) -> some View {
        HStack(spacing: 4) {
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                    // The chip carries the selected trait already.
                    .accessibilityHidden(true)
            }
            chipName(genre)
                .minimumScaleFactor(0.75)
        }
        // Clear of the ring at the capsule's ends.
        .padding(.horizontal, Self.chipLabelInset)
    }

    /// How much white the chosen chip's fill gains. The label on it is white
    /// too, so this is bounded by the label: 0.14 took it from 6.6:1 to
    /// 4.8:1, under every other chip's. The ring and the checkmark carry the
    /// state; this only warms the chip.
    private static let selectedChipLift: Double = 0.06

    /// What the `.glass` button style put round a chip's label, kept so the
    /// chips are the size they were: about 50 pt tall.
    private static let chipPadding = CGSize(width: 12, height: 6)
    private static let chipLabelInset: CGFloat = 8

    private func toggle(_ genre: FirstRunGenre) {
        didEditSelection = true
        selection = selection == genre ? nil : genre
    }

    private func genreChipIdentifier(_ genre: FirstRunGenre) -> String {
        "welcomeGenre.\(genre.rawValue)"
    }
}

/// The welcome screen's own colours, fixed rather than per-appearance.
///
/// The brand tokens change with the appearance, and white type cannot hold
/// 4.5:1 on both variants of the accent. These do not change, so every pairing
/// on the screen has one contrast ratio to check: white on the gradient is
/// 5.97:1 at the top and 11.59:1 at the bottom, the secondary text 5.16:1 at
/// its worst, and the ink on a white control 11.59:1.
private enum WelcomePalette {
    /// The light-appearance accent, a step deeper so the secondary text passes on it.
    static let top = Color(red: 0.04, green: 0.40, blue: 0.68)
    static let bottom = Color(red: 0.03, green: 0.22, blue: 0.44)
    /// Label colour on Get Started, the one white control: the gradient's own deep end.
    static let ink = bottom
    static let secondaryText = Color.white.opacity(0.9)
}

/// Equal-width columns for the chips, as many as the widest chip allows: three
/// on a phone at the default text size, two once "Christmas" no longer fits a
/// third of the width, one at the accessibility sizes.
///
/// A `LazyVGrid` cannot do this. Its column count comes from a fixed minimum,
/// not from the text, so a count that suits one text size truncates at the
/// next. Rows fill in reading order, which keeps the chips in the order
/// `FirstRunGenre` declares them.
private struct GenreChipGrid: Layout {
    let spacing: CGFloat

    /// Six chips divide evenly into each of these, so no row is left ragged.
    private static let columnChoices = [3, 2, 1]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let grid = arrangement(width: proposal.width, subviews: subviews)
        return CGSize(width: grid.width, height: grid.height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let grid = arrangement(width: bounds.width, subviews: subviews)
        let cell = ProposedViewSize(width: grid.columnWidth, height: grid.rowHeight)
        for (index, subview) in subviews.enumerated() {
            let column = CGFloat(index % grid.columns)
            let row = CGFloat(index / grid.columns)
            subview.place(
                at: CGPoint(
                    x: bounds.minX + column * (grid.columnWidth + spacing),
                    y: bounds.minY + row * (grid.rowHeight + spacing),
                ),
                proposal: cell,
            )
        }
    }

    private struct Arrangement {
        let columns: Int
        let rows: Int
        let columnWidth: CGFloat
        let rowHeight: CGFloat
        let spacing: CGFloat

        var width: CGFloat {
            CGFloat(columns) * columnWidth + CGFloat(columns - 1) * spacing
        }

        var height: CGFloat {
            CGFloat(rows) * rowHeight + CGFloat(max(rows - 1, 0)) * spacing
        }
    }

    /// `width` is nil or infinite when a parent asks for the ideal size; the
    /// answer then is the widest arrangement at the chips' natural width.
    private func arrangement(width: CGFloat?, subviews: Subviews) -> Arrangement {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let columns: Int
        let columnWidth: CGFloat
        if let width, width.isFinite {
            columns = Self.columnChoices.first { count in
                // Half a point of slack: a width handed back from this
                // layout's own ideal size must not lose a column to rounding.
                CGFloat(count) * widest + CGFloat(count - 1) * spacing <= width + 0.5
            } ?? 1
            columnWidth = max((width - CGFloat(columns - 1) * spacing) / CGFloat(columns), 0)
        } else {
            columns = Self.columnChoices.max() ?? 1
            columnWidth = widest
        }

        let cell = ProposedViewSize(width: columnWidth, height: nil)
        let rowHeight = subviews.map { $0.sizeThatFits(cell).height }.max() ?? 0
        return Arrangement(
            columns: columns,
            rows: (subviews.count + columns - 1) / columns,
            columnWidth: columnWidth,
            rowHeight: rowHeight,
            spacing: spacing,
        )
    }
}

#Preview("Seasonal") {
    WelcomeOverlayView(preselected: .christmas, onContinue: { _ in })
}

#Preview("No preset") {
    WelcomeOverlayView(onContinue: { _ in })
}
