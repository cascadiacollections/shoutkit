import DesignSystem
import Persistence
import Playback
import RadioDirectory
import SwiftUI

/// Recently Played on Listen Now: a shelf of poster tiles, or rows at the
/// accessibility text sizes.
///
/// Its own view because it is the one section of the screen that is the
/// listener's rather than the directory's, with its own dismissal, and
/// `ListenNowView` had grown past what one type should hold. The parent still
/// owns which recents are displayed and what dismissing one does.
struct ListenNowRecentsSection: View {
    let displayed: [RecentStation]
    let favoriteGlowTrigger: Int
    let favoriteGlowStationID: Station.ID?
    let onToggleFavorite: (Station) -> Void
    let onDismiss: (Station) -> Void

    @Environment(\.playbackController) private var playback
    @Environment(\.libraryStore) private var library
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if displayed.isEmpty == false {
            VStack(alignment: .leading, spacing: ShoutKitSpacing.small) {
                SectionHeaderView(String(localized: "Recently Played", bundle: .module))
                recentStations(displayed)
            }
        }
    }

    @ViewBuilder
    private func recentStations(_ displayed: [RecentStation]) -> some View {
        let removeAction: (Station) -> StationRowAction = { station in
            StationRowAction(
                title: String(localized: "Remove from Recently Played", bundle: .module),
                systemImage: "clock.badge.xmark",
            ) {
                onDismiss(station)
            }
        }
        if dynamicTypeSize.isAccessibilitySize {
            ListenNowStationRows(
                stations: displayed.map(\.station),
                favoriteGlowTrigger: favoriteGlowTrigger,
                favoriteGlowStationID: favoriteGlowStationID,
                onToggleFavorite: onToggleFavorite,
                removeAction: removeAction,
            )
        } else {
            // A shelf of the same poster tiles the grid below uses, not
            // full-width rows. Rows put a solid card floating above a
            // card-less grid — the one place on this screen where two
            // visual languages met. Distinguishing a short personal list
            // from a long popular one by axis reads as intended; doing it
            // by component read as unfinished.
            //
            // Dismissal stays in the tile's context menu (and as a
            // VoiceOver action), which is where iOS puts "remove this
            // suggestion" and where the row had already moved it.
            StationCarousel(
                stations: displayed.map(\.station),
                phase: { playback?.phase(for: $0) ?? .idle },
                isFavorite: { library?.isFavorite($0) ?? false },
                onTap: { playback?.toggle($0) },
                onToggleFavorite: library.map { _ in { onToggleFavorite($0) } },
                removeAction: removeAction,
                decorateCard: { station, card in
                    card.favoriteAddedGlow(
                        trigger: favoriteGlowTrigger,
                        isTarget: favoriteGlowStationID == station.id,
                        reduceMotion: reduceMotion,
                    )
                    .confirmationSparkle(
                        trigger: favoriteGlowTrigger,
                        color: .shoutKitHighlight,
                        isTarget: favoriteGlowStationID == station.id,
                        reduceMotion: reduceMotion,
                    )
                },
            )
        }
    }
}
