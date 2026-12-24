import Playback
import RadioDirectory
import SwiftUI

/// A poster-style station tile: square artwork over a name and one line of
/// metadata.
///
/// Two widths. **Fixed** for a horizontal carousel, where the card's width is
/// what makes the next card peek in from the trailing edge. **Flexible** — the
/// default for ``ShoutKitLayout/artworkColumns`` — where the grid decides the
/// width and the tile fills it.
///
/// Presentational only; state and callbacks come from the feature layer, same
/// contract as ``StationRow``.
public struct StationCard: View {
    private static let removeFavoriteTitle = String(localized: "Remove Favorite", bundle: .module)
    private static let addFavoriteTitle = String(localized: "Add to Favorites", bundle: .module)
    private static let pausesPlaybackHint = String(localized: "Pauses playback", bundle: .module)
    private static let playsStationHint = String(localized: "Plays this station", bundle: .module)

    private let station: Station
    private let phase: StationPlaybackPhase
    private let isFavorite: Bool
    private let onTap: () -> Void
    private let onToggleFavorite: (() -> Void)?
    private let removeAction: StationRowAction?
    /// `nil` fills the container; a value pins the tile to that width.
    @ScaledMetric(relativeTo: .headline) private var fixedWidth: CGFloat = 150
    private let hasFixedWidth: Bool
    /// The unscaled width a fixed tile was asked for — the base of ``cardWidth``.
    private let baseFixedWidth: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// How far a fixed tile may grow with Dynamic Type, as a multiple of the
    /// width it was asked for.
    ///
    /// Unbounded, a 150 pt shelf tile scaled with `.headline` reaches ~350 pt at
    /// AX3 — more than the 343 pt between an iPhone SE's margins — and ~470 pt
    /// at AX5, wider than its whole screen. Either way the next tile no longer
    /// peeks in (the only cue the shelf scrolls) and the artwork decodes at a
    /// size nobody can see. 1.6× is roughly where scaling stops at the first
    /// accessibility size: 240 pt on the SE leaves the next tile visibly
    /// peeking past the 16 pt margins. The caption still grows; it wraps
    /// instead (see ``subtitleLineLimit``).
    private static let maximumFixedWidthScale: CGFloat = 1.6

    /// A tile that fills the width its container gives it — the poster grid.
    public init(
        station: Station,
        phase: StationPlaybackPhase,
        isFavorite: Bool = false,
        onTap: @escaping () -> Void,
        onToggleFavorite: (() -> Void)? = nil,
        removeAction: StationRowAction? = nil,
    ) {
        self.station = station
        self.phase = phase
        self.isFavorite = isFavorite
        self.onTap = onTap
        self.onToggleFavorite = onToggleFavorite
        self.removeAction = removeAction
        hasFixedWidth = false
        baseFixedWidth = 150
    }

    /// A tile pinned to `width`, for horizontal carousels.
    public init(
        station: Station,
        phase: StationPlaybackPhase,
        width: CGFloat,
        isFavorite: Bool = false,
        onTap: @escaping () -> Void,
        onToggleFavorite: (() -> Void)? = nil,
        removeAction: StationRowAction? = nil,
    ) {
        self.station = station
        self.phase = phase
        self.isFavorite = isFavorite
        self.onTap = onTap
        self.onToggleFavorite = onToggleFavorite
        self.removeAction = removeAction
        _fixedWidth = ScaledMetric(wrappedValue: width, relativeTo: .headline)
        hasFixedWidth = true
        baseFixedWidth = width
    }

    /// The fixed tile's width: scaled with Dynamic Type, capped at
    /// ``maximumFixedWidthScale``.
    private var cardWidth: CGFloat {
        min(fixedWidth, baseFixedWidth * Self.maximumFixedWidthScale)
    }

    /// The name always gets two lines. On a ~115 pt tile one line holds about
    /// fourteen characters, and "Radio Paradise Main Mix" cut to "Radio
    /// Paradise…" no longer says which Radio Paradise it is.
    private static let nameLineLimit = 2

    /// The metadata line stays on one line at the standard sizes; at the
    /// accessibility sizes a caption cut to its first few glyphs says nothing,
    /// so it wraps too.
    private var subtitleLineLimit: Int {
        dynamicTypeSize.isAccessibilitySize ? 2 : 1
    }

    private var isActive: Bool {
        phase == .playing || phase == .paused || phase == .loading
    }

    public var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: ShoutKitSpacing.small - 2) {
                artwork
                    .overlay(alignment: .topTrailing) { favoriteBadge }
                caption
            }
            .frame(width: hasFixedWidth ? cardWidth : nil, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(phase == .playing ? Self.pausesPlaybackHint : Self.playsStationHint)
        .accessibilityAddTraits(.isButton)
        // The context menu is invisible to VoiceOver, so expose the same action
        // as a custom action too — same pairing as `StationRow`.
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
        // The shape the tile lifts out of when the context menu opens. Left to
        // the system it is the view's bounds — square corners around a tile
        // whose artwork is a continuous rounded rectangle, so a poster
        // grid squared itself off under the finger and the menu flew out of a
        // shape that wasn't on screen a moment earlier.
        //
        // Outset by a small step rather than tracing the bounds exactly: the
        // caption runs to the leading edge and sits inside the bottom corner,
        // so a corner radius drawn *on* the bounds would cut the first glyph of
        // the subtitle. The outset also gives the lifted platter a margin, which
        // is what the system players' poster previews look like.
        .contentShape(
            .contextMenuPreview,
            RoundedRectangle(cornerRadius: ShoutKitRadius.poster, style: .continuous)
                .inset(by: -ShoutKitSpacing.small),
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

    @ViewBuilder
    private var artwork: some View {
        if hasFixedWidth {
            StationArtworkView(
                artworkURL: station.artworkURL,
                size: cardWidth,
                cornerRadius: ShoutKitRadius.poster,
                isPlaying: phase == .playing,
                placeholderSeed: station.name,
            )
        } else {
            StationArtworkView.filling(
                artworkURL: station.artworkURL,
                cornerRadius: ShoutKitRadius.poster,
                isPlaying: phase == .playing,
                placeholderSeed: station.name,
            )
        }
    }

    /// A favorited tile says so on its artwork: a red heart on a small white
    /// disc in the top trailing corner, on every tile.
    ///
    /// The third place this mark has been. A bare white heart on the artwork
    /// vanished on the pale logos most stations have. The same heart on a dark
    /// disc was legible and the heaviest thing on the tile. Beside the
    /// metadata, where a ``StationRow`` puts it, it took a fifth of a narrow
    /// tile's only caption line ("Eclectic / In…"), and leaving it off the
    /// narrow tiles meant a saved station was marked in the grid and not on
    /// the shelf above it. The disc is what makes it hold on any artwork: on a
    /// dark logo the white carries it, on a white one the red does, and it is
    /// the same pairing Now Playing uses for a saved station.
    @ViewBuilder
    private var favoriteBadge: some View {
        if isFavorite {
            Image(systemName: "heart.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.shoutKitSavedHeart)
                .frame(width: 20, height: 20)
                .background(.white, in: Circle())
                .shadow(color: .black.opacity(0.22), radius: 1.5, y: 0.5)
                .padding(ShoutKitSpacing.extraSmall)
                // Decorative: "favorite" is already in the tile's label, and a
                // second announcement of it here would just be a repeat.
                .accessibilityHidden(true)
        }
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(station.name)
                .font(.shoutKitCardTitle)
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                // No space reserved for the second line. Reserving it lined up
                // the metadata across a row of tiles and left a blank line
                // between a short name and its own metadata, which is the
                // worse of the two: the artwork already aligns the row.
                .lineLimit(Self.nameLineLimit)
                .multilineTextAlignment(.leading)

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(subtitleLineLimit)
        }
        // Without this the line limit is never reached: in a grid cell the
        // aspect-fit artwork above is the flexible child, and the caption is
        // proposed only the height left over — one line — and truncates there
        // regardless of `lineLimit`. Seen on an iPhone SE simulator at AX3.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Genre, or the listener count when there is one. The genre is
    /// `displayGenre`, not `genre`: a station saved by a build that stored the
    /// directory's first tag would otherwise still be captioned "1930".
    ///
    /// Bitrate used to appear here whenever a station reported no listeners,
    /// which meant a grid of tiles captioned "Eclectic / Indie · 160 kbps".
    /// A poster caption has room for one fact, and for choosing what to play
    /// that fact is not the encoder setting.
    private var subtitle: String {
        if station.listenerCount > 0 {
            return "\(station.listenerCount.formatted()) listeners"
        }
        return station.displayGenre
    }

    private var accessibilityLabel: String {
        "\(station.name), \(subtitle)" + (isFavorite ? ", favorite" : "")
    }
}

#Preview {
    ScrollView {
        LazyVGrid(columns: ShoutKitLayout.artworkColumns, spacing: ShoutKitSpacing.medium) {
            ForEach(PreviewRadioDirectory.sampleStations) { station in
                StationCard(
                    station: station,
                    phase: station.id == PreviewRadioDirectory.sampleStations.first?.id ? .playing : .idle,
                    isFavorite: station.id == PreviewRadioDirectory.sampleStations.last?.id,
                    onTap: {},
                    onToggleFavorite: {},
                )
            }
        }
        .padding()
    }
    .tint(.shoutKitAccent)
}

#Preview("iPhone SE · AX3", traits: .iPhoneSE) {
    ScrollView {
        LazyVGrid(columns: ShoutKitLayout.artworkColumns, spacing: ShoutKitSpacing.medium) {
            ForEach(PreviewRadioDirectory.sampleStations) { station in
                StationCard(station: station, phase: .idle, onTap: {})
            }
        }
        .padding()
    }
    .dynamicTypeSize(.narrowScreenPreview)
    .tint(.shoutKitAccent)
}
