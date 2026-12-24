import DesignSystem
import SwiftUI

/// What `GenreChips` needs to end its run with "More Genres" or "Fewer Genres".
struct GenreDisclosure {
    /// Whether every genre is showing, which is what the control offers to undo.
    let isExpanded: Bool
    let onToggle: () -> Void
}

/// The control that shows or hides the genres past the first screenful, drawn
/// as the last item of the chip run.
///
/// It was a line of tinted text under the chips: about 16 pt tall, with no
/// shape to aim at, and reading as a sentence about the list rather than as
/// part of it. It now takes a chip's place, height and capsule, so it is found
/// where the list ends.
///
/// It is deliberately not glass. The chips are choices and this is an action,
/// and one more glass capsule in the run would be read as one more genre.
/// It is not tinted either. A tinted label on a wash of the tint was tried:
/// in the run it read as a genre that was selected, and the accent on its own
/// wash was 3.9:1. A flat neutral fill, the label's colour and a chevron say
/// "there is more" and nothing else. The fill and its rim are the system's
/// own (a fill and a separator), which are stronger in the dark appearance: 8%
/// of the label colour was about 1.1:1 on black, and the control read as loose text
/// among chips that have an edge.
struct GenreDisclosureButton: View {
    let disclosure: GenreDisclosure

    /// Padding around the label, standing in for what the glass styles add
    /// around a chip's. With `ChipMetrics.labelMinHeight` the vertical one
    /// makes this 36 pt tall at the default text size, as a chip is.
    private static let labelPadding = EdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14)

    var body: some View {
        Button(action: disclosure.onToggle) {
            HStack(spacing: ShoutKitSpacing.extraSmall) {
                Text(title)
                Image(systemName: disclosure.isExpanded ? "chevron.up" : "chevron.down")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(.primary)
            // A floor, as on the chips, so the label can wrap and grow at the
            // accessibility sizes instead of being cut to a fixed height.
            .frame(minHeight: ChipMetrics.labelMinHeight)
            .padding(Self.labelPadding)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            .overlay { Capsule().strokeBorder(Color(uiColor: .separator)) }
            // The target, inside the label where a plain button looks for it:
            // the same reach past the capsule that the chips have.
            .padding(.vertical, ChipMetrics.targetOutset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Gives back what the target added, so the layout sees the capsule
        // and this sits on a row at a chip's height.
        .padding(.vertical, -ChipMetrics.targetOutset)
    }

    private var title: String {
        disclosure.isExpanded
            ? String(localized: "Fewer Genres", bundle: .module)
            : String(localized: "More Genres", bundle: .module)
    }
}
