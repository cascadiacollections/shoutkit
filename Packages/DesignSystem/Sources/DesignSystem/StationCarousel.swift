import Playback
import RadioDirectory
import SwiftUI

/// A horizontal shelf of ``StationCard``s.
///
/// The place for a short, personal, *ordered* list — Recently Played — sitting
/// above a vertical grid of a longer one. Distinguishing the two by axis keeps
/// a single visual language (poster tiles everywhere) where using a different
/// component for each meant a full-width card floating above a card-less grid.
///
/// This is not the carousel the 2026-09-03 pass removed. That one held the head
/// of the *same* list the grid below it continued, which is what made it a
/// second shape for one thing.
public struct StationCarousel<DecoratedCard: View>: View {
    private let stations: [Station]
    private let phase: (Station) -> StationPlaybackPhase
    private let isFavorite: (Station) -> Bool
    private let onTap: (Station) -> Void
    private let onToggleFavorite: ((Station) -> Void)?
    private let removeAction: ((Station) -> StationRowAction)?
    private let decorateCard: (Station, StationCard) -> DecoratedCard
    private let tileWidth: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The width a shelf tile had before the grid went to three columns, and
    /// the one it keeps at the accessibility text sizes, where a
    /// ``ShoutKitLayout/shelfTileWidth`` tile cannot hold a station name.
    /// Listen Now does not get here: it draws rows at those sizes. This keeps
    /// the shelf usable for any other caller.
    public static var accessibilityTileWidth: CGFloat {
        150
    }

    /// A shelf whose cards the caller can wrap — the feature layer uses this
    /// for effects DesignSystem itself must not import.
    public init(
        stations: [Station],
        phase: @escaping (Station) -> StationPlaybackPhase,
        isFavorite: @escaping (Station) -> Bool = { _ in false },
        onTap: @escaping (Station) -> Void,
        onToggleFavorite: ((Station) -> Void)? = nil,
        removeAction: ((Station) -> StationRowAction)? = nil,
        tileWidth: CGFloat = ShoutKitLayout.shelfTileWidth,
        @ViewBuilder decorateCard: @escaping (Station, StationCard) -> DecoratedCard,
    ) {
        self.stations = stations
        self.phase = phase
        self.isFavorite = isFavorite
        self.onTap = onTap
        self.onToggleFavorite = onToggleFavorite
        self.removeAction = removeAction
        self.tileWidth = tileWidth
        self.decorateCard = decorateCard
    }

    /// `tileWidth` at the standard text sizes; no narrower than
    /// ``accessibilityTileWidth`` at the accessibility ones.
    private var resolvedTileWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? max(tileWidth, Self.accessibilityTileWidth) : tileWidth
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: ShoutKitLayout.posterSpacing) {
                ForEach(stations) { station in
                    // The fixed-width initializer: a shelf card's width is what
                    // makes the next one peek in from the trailing edge, so it
                    // can't be left to the container the way a grid tile's is.
                    decorateCard(
                        station,
                        StationCard(
                            station: station,
                            phase: phase(station),
                            width: resolvedTileWidth,
                            isFavorite: isFavorite(station),
                            onTap: { onTap(station) },
                            onToggleFavorite: onToggleFavorite.map { toggle in { toggle(station) } },
                            removeAction: removeAction?(station),
                        ),
                    )
                }
            }
            .padding(.bottom, 4)
        }
        // The shelf scrolls edge to edge; its content keeps the screen's
        // margins via the caller's padding, which a clipped ScrollView would
        // otherwise cut the peeking card off at.
        .scrollClipDisabled()
    }
}

public extension StationCarousel where DecoratedCard == StationCard {
    init(
        stations: [Station],
        phase: @escaping (Station) -> StationPlaybackPhase,
        isFavorite: @escaping (Station) -> Bool = { _ in false },
        onTap: @escaping (Station) -> Void,
        onToggleFavorite: ((Station) -> Void)? = nil,
        removeAction: ((Station) -> StationRowAction)? = nil,
        tileWidth: CGFloat = ShoutKitLayout.shelfTileWidth,
    ) {
        self.init(
            stations: stations,
            phase: phase,
            isFavorite: isFavorite,
            onTap: onTap,
            onToggleFavorite: onToggleFavorite,
            removeAction: removeAction,
            tileWidth: tileWidth,
            decorateCard: { _, card in card },
        )
    }
}

#Preview {
    StationCarousel(
        stations: PreviewRadioDirectory.sampleStations,
        phase: { _ in .idle },
        onTap: { _ in },
    )
    .padding()
    .tint(.shoutKitAccent)
}

#Preview("iPhone SE · AX3", traits: .iPhoneSE) {
    StationCarousel(
        stations: PreviewRadioDirectory.sampleStations,
        phase: { _ in .idle },
        onTap: { _ in },
    )
    .padding()
    .dynamicTypeSize(.narrowScreenPreview)
    .tint(.shoutKitAccent)
}
