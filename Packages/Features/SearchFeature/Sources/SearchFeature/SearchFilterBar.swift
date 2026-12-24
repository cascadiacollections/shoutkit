import DesignSystem
import SwiftUI

/// The filter control, in the content rather than the navigation bar.
///
/// It was a toolbar button, and on iPhone it could not be reached: the Search
/// tab focuses its field as it appears, and while the field is active the
/// navigation bar's items are not on screen (the 2026-12-23 baseline
/// screenshots show none). Bitrate, tag and country filters existed and nobody
/// on a phone could open them. This sits at the top of every state of the
/// screen instead, in the same place whether there are genres, results or
/// nothing below it.
///
/// One glass shape, so no `GlassEffectContainer`: a container around a single
/// shape is the wrapper that got `GlassActionCluster` deleted. "Clear" is plain
/// text for the same reason — a second glass shape beside the first would need
/// one.
struct SearchFilterBar: View {
    /// How many filters are set. Zero draws the quiet control.
    let activeCount: Int
    let onOpen: () -> Void
    let onClear: () -> Void

    private var isActive: Bool {
        activeCount > 0
    }

    var body: some View {
        HStack(spacing: ShoutKitSpacing.small) {
            // The same reach above and below as a genre chip, which makes the
            // control a 44 pt target while it draws at a chip's height.
            filterButton
                .chipTouchTarget(perform: onOpen)

            if isActive {
                clearButton
            }
        }
    }

    /// The smallest target worth offering, as a floor under "Clear".
    private static let minimumTarget: CGFloat = 44

    /// Still plain text, but no longer only as tall as its text, which was
    /// about 18 pt beside a control that had just been made a 44 pt target.
    /// The floor is inside the label, where a borderless button looks for its
    /// shape, and a floor rather than a size so the word grows with the text.
    private var clearButton: some View {
        Button(action: onClear) {
            Text(String(localized: "Clear", bundle: .module))
                .font(.subheadline.weight(.medium))
                .frame(minWidth: Self.minimumTarget, minHeight: Self.minimumTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        // Gives back what the target added above and below, so the bar stays
        // the height of the filter control whether or not this is showing.
        .padding(.vertical, -ChipMetrics.targetOutset)
        // "Clear" is enough beside the control it clears; read out on its
        // own it is not.
        .accessibilityLabel(String(localized: "Clear Filters", bundle: .module))
    }

    /// Two branches rather than one style value, as in `GenreChips`:
    /// `ButtonStyle` has no type-erased box. The label is the same
    /// "Search Filters" the toolbar button carries, so VoiceOver and UI
    /// automation find one control under one name on every layout.
    @ViewBuilder
    private var filterButton: some View {
        if isActive {
            Button(action: onOpen) { label }
                .buttonStyle(.glassProminent)
                .accessibilityLabel(String(localized: "Search Filters", bundle: .module))
                .accessibilityValue(String(localized: "\(activeCount) active", bundle: .module))
        } else {
            Button(action: onOpen) { label }
                .buttonStyle(.glass)
                // Label-coloured while nothing is set, as the unselected genre
                // chips are, so the tint is left to mean "filters are on".
                // `Color.primary` for the reason given in `GenreChips`.
                .foregroundStyle(Color.primary)
                .accessibilityLabel(String(localized: "Search Filters", bundle: .module))
        }
    }

    private var label: some View {
        HStack(spacing: ShoutKitSpacing.extraSmall) {
            Image(systemName: "line.3.horizontal.decrease")
            Text(String(localized: "Filters", bundle: .module))

            if isActive {
                Text(activeCount, format: .number)
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    // A step of the label's own colour, so the badge reads on
                    // the tinted control in either appearance.
                    .background(.tertiary, in: Capsule())
            }
        }
        .font(.subheadline.weight(.medium))
        // A floor under the label, shared with the genre chips, which brings
        // the control to about 36 pt and still lets it grow with the text.
        .frame(minHeight: ChipMetrics.labelMinHeight)
    }
}
