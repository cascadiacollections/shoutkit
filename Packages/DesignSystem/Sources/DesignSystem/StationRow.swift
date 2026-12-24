import Playback
import RadioDirectory
import SwiftUI

/// An extra, destructive row action — offered in the row's context menu and as a
/// VoiceOver custom action. The title is supplied by the feature layer because
/// it's localized in that module's string catalog, not this one.
public struct StationRowAction {
    public let title: String
    public let systemImage: String
    public let perform: () -> Void

    public init(title: String, systemImage: String, perform: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.perform = perform
    }
}

/// A reusable station list row: artwork, name, metadata, and, for the current
/// station only, an indicator on the trailing edge that reflects the shared
/// playback phase. Presentational only — state and callbacks are injected by
/// the feature layer.
///
/// The row is the button and carries no picture of one (see `playbackState`);
/// glass is kept for things that are pressed on their own.
///
/// The whole row is a single `Button` rather than a tap-gesture surface wrapping a
/// second, separate `Button` — nesting a button inside a tappable region produces
/// ambiguous hit-testing and collapses to one confusing VoiceOver element.
public struct StationRow: View {
    // `String(localized:bundle: .module)`, not bare literals: a `LocalizedStringKey`
    // built from a literal in a package resolves against `Bundle.main` — the *app's*
    // bundle — so the keys in this package's catalog are never consulted and the
    // strings ship untranslated. Same reasoning as DirectoryUnavailableView's
    // "Try Again". These four keys already existed in Localizable.xcstrings and were
    // dead entries until now.
    private static let pausesPlaybackHint = String(localized: "Pauses playback", bundle: .module)
    private static let playsStationHint = String(localized: "Plays this station", bundle: .module)
    private static let removeFavoriteTitle = String(localized: "Remove Favorite", bundle: .module)
    private static let addFavoriteTitle = String(localized: "Add to Favorites", bundle: .module)

    private let station: Station
    private let phase: StationPlaybackPhase
    private let isFavorite: Bool
    private let onTap: () -> Void
    private let onToggleFavorite: (() -> Void)?
    private let removeAction: StationRowAction?
    private let showsFavoriteBadge: Bool
    private let showsCardBackground: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameter showsFavoriteBadge: Whether a favorited station carries a
    ///   small heart beside its name. On by default, so a search result or a
    ///   recent says it is already saved; a list that is nothing but favorites
    ///   turns it off rather than print a heart on every row.
    /// - Parameter showsCardBackground: Whether the row draws its own filled
    ///   card, tinted when it is the current station. On by default. A list
    ///   that already gives its rows a surface, or separates them with
    ///   dividers, turns it off. The current station is then marked by its
    ///   tinted name and the indicator on its trailing edge alone: a tinted
    ///   card inset in a list's own card left a sliver of the list's colour
    ///   round it, and was a third signal for one fact.
    public init(
        station: Station,
        phase: StationPlaybackPhase,
        isFavorite: Bool = false,
        showsFavoriteBadge: Bool = true,
        showsCardBackground: Bool = true,
        onTap: @escaping () -> Void,
        onToggleFavorite: (() -> Void)? = nil,
        removeAction: StationRowAction? = nil,
    ) {
        self.station = station
        self.phase = phase
        self.isFavorite = isFavorite
        self.showsFavoriteBadge = showsFavoriteBadge
        self.showsCardBackground = showsCardBackground
        self.onTap = onTap
        self.onToggleFavorite = onToggleFavorite
        self.removeAction = removeAction
    }

    /// The row's own padding before its artwork. A caller that draws the row
    /// with no card and wants the artwork on its margin pulls the row out by
    /// this much.
    public static var leadingPadding: CGFloat {
        ShoutKitSpacing.extraSmall + 2
    }

    /// Where the row's text starts, from its leading edge: the leading
    /// padding, the artwork, and the gap between them. For a caller that
    /// draws its own separator under the text, as a list does.
    public static var textLeadingInset: CGFloat {
        leadingPadding + StationArtworkView.listSize + ShoutKitSpacing.small + 2
    }

    private var isActive: Bool {
        phase == .playing || phase == .paused || phase == .loading
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(spacing: ShoutKitSpacing.small + 2) {
                StationArtworkView(
                    artworkURL: station.artworkURL,
                    placeholderSeed: station.name,
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(station.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .lineLimit(nameLineLimit)

                    HStack(spacing: ShoutKitSpacing.extraSmall) {
                        favoriteBadge
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(subtitleLineLimit)
                    }
                }
                // Claim the wrapped height rather than whatever the row is
                // proposed, so the line limits above are what decides. The same
                // guard `StationCard`'s caption needed in a grid cell, where
                // without it the text truncated at one line whatever its limit.
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: ShoutKitSpacing.small)

                playbackState
            }
            .padding(.vertical, ShoutKitSpacing.extraSmall)
            .padding(.leading, Self.leadingPadding)
            .padding(.trailing, ShoutKitSpacing.small)
            .background {
                RoundedRectangle(cornerRadius: ShoutKitRadius.medium, style: .continuous)
                    .fill(rowFill)
            }
            // With no card the fill is clear, and a plain button is only
            // hit-testable where it draws: the gap after a short name and the
            // padding round it would not have played the station.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        // A tap while connecting stops it, as a tap while playing does.
        .accessibilityHint(phase == .playing || phase == .loading ? Self.pausesPlaybackHint : Self.playsStationHint)
        // The tinted name and the indicator are for the eye. Without this a
        // paused or connecting station read exactly as every other row.
        .accessibilityAddTraits(isActive ? .isSelected : [])
        // The context menu is invisible to VoiceOver, so expose the same actions
        // as custom actions too.
        .accessibilityActions {
            if onToggleFavorite != nil {
                Button(isFavorite ? Self.removeFavoriteTitle : Self.addFavoriteTitle) {
                    onToggleFavorite?()
                }
            }
            if let removeAction {
                Button(removeAction.title, action: removeAction.perform)
            }
        }
        // The shape the row lifts out of when the context menu opens. Without
        // it the system uses the view's bounds — a square-cornered rectangle
        // around a row whose background is a 16 pt continuous rounded
        // rectangle, so the corners squared off for the duration of the
        // long-press and the menu appeared to fly out of a different view than
        // the one under the finger. Same radius and style as the card above,
        // which the preview is when the row draws one.
        .contentShape(
            .contextMenuPreview,
            RoundedRectangle(cornerRadius: ShoutKitRadius.medium, style: .continuous),
        )
        .contextMenu {
            if let onToggleFavorite {
                Button {
                    onToggleFavorite()
                } label: {
                    Label(isFavorite ? Self.removeFavoriteTitle : Self.addFavoriteTitle,
                          systemImage: isFavorite ? "heart.slash" : "heart")
                }
            }
            if let removeAction {
                Button(role: .destructive, action: removeAction.perform) {
                    Label(removeAction.title, systemImage: removeAction.systemImage)
                }
            }
        }
    }

    private var rowFill: AnyShapeStyle {
        guard showsCardBackground else { return AnyShapeStyle(.clear) }
        return isActive ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(Color.shoutKitCardBackground)
    }

    /// What the current station's row is doing, on its trailing edge. Not a
    /// control: the whole row is the button.
    ///
    /// Only the current station has one. Every row used to end in a play
    /// glyph — first on a glass circle, which put a dozen pieces of glass on a
    /// list of content, then bare and grey, which read as disabled or as a
    /// disclosure chevron. A row that plays when tapped does not need a
    /// picture of a play button to say so, and the system players' lists do
    /// not have one. What is worth the width is the one thing the listener
    /// cannot otherwise see from here: which station is on, and whether it is
    /// playing, connecting or paused. The equalizer is on the trailing edge
    /// rather than over the artwork so the logo stays readable.
    @ViewBuilder
    private var playbackState: some View {
        if reservesIndicatorWidth {
            Group {
                switch phase {
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                case .playing:
                    PlayingIndicator(color: .shoutKitAccent)
                case .paused:
                    PlayingIndicator(color: .shoutKitAccent, isAnimating: false)
                case .idle, .failed:
                    // Not `EmptyView`: a frame on no view is no view, and the
                    // width this is here to hold was not held.
                    Color.clear
                }
            }
            .frame(width: 28, height: 44)
            // The row carries the selected trait for the current station.
            .accessibilityHidden(true)
        }
    }

    /// Only the current station's row gives up width for the indicator.
    ///
    /// It was held on every row at the standard sizes, so a name did not
    /// re-truncate when its station started. That spared one row a change of
    /// ellipsis at the moment it is tapped, and cost every other row on the
    /// screen the tail of its name with empty space beside it: "NPR 24 Hour
    /// Program Str…" in a row with room for the whole of it, and the tail is
    /// often what tells two streams apart ("320k AAC").
    private var reservesIndicatorWidth: Bool {
        isActive
    }

    /// Says "already saved" where the eye is when it reads the row.
    @ViewBuilder
    private var favoriteBadge: some View {
        if isFavorite, showsFavoriteBadge {
            Image(systemName: "heart.fill")
                .font(.caption2)
                .foregroundStyle(Color.shoutKitHighlight)
                // Decorative: "favorite" is already in the row's label.
                .accessibilityHidden(true)
        }
    }

    /// One line at the standard sizes, where a row is a scannable list entry.
    /// At the accessibility sizes the text column between the artwork and the
    /// indicator is ~240 pt on a 375 pt-wide iPhone SE, which at AX3 is a
    /// handful of glyphs — a station name cut to "KEX…"
    /// identifies nothing. Wrapping there is what the system lists do.
    private var nameLineLimit: Int {
        dynamicTypeSize.isAccessibilitySize ? 3 : 1
    }

    private var subtitleLineLimit: Int {
        dynamicTypeSize.isAccessibilitySize ? 2 : 1
    }

    /// `displayGenre`, not `genre`, for the reason `StationCard` gives.
    private var subtitle: String {
        let genre = station.displayGenre
        if station.listenerCount > 0 {
            return "\(genre) · \(station.listenerCount.formatted()) listeners"
        }
        if let bitrate = station.bitrate {
            return "\(genre) · \(bitrate) kbps"
        }
        return genre
    }

    private var accessibilityLabel: String {
        "\(station.name), \(subtitle)" + (isFavorite ? ", favorite" : "")
    }
}

#Preview {
    VStack {
        StationRow(
            station: PreviewRadioDirectory.sampleStations[0],
            phase: .playing,
            isFavorite: true,
            onTap: {},
            onToggleFavorite: {},
        )
        StationRow(
            station: PreviewRadioDirectory.sampleStations[2],
            phase: .idle,
            onTap: {},
        )
    }
    .padding()
    .tint(.shoutKitAccent)
}

#Preview("iPhone SE · AX3", traits: .iPhoneSE) {
    ScrollView {
        VStack {
            ForEach(PreviewRadioDirectory.sampleStations) { station in
                StationRow(
                    station: station,
                    phase: station.id == PreviewRadioDirectory.sampleStations.first?.id ? .playing : .idle,
                    onTap: {},
                )
            }
        }
        .padding()
    }
    .dynamicTypeSize(.narrowScreenPreview)
    .tint(.shoutKitAccent)
}
