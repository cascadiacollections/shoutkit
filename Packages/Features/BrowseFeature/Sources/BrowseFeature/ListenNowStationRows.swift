import DesignSystem
import Playback
import RadioDirectory
import SwiftUI

/// Stations as full-width rows: what Listen Now draws in place of its poster
/// tiles at the accessibility text sizes.
///
/// A poster tile is a picture with a caption, and at AX3 the caption needs
/// more room than the picture. The shelf showed one station and half of the
/// next; the grid started below the fold. A row puts the name beside a small
/// logo and lets it wrap, which is what the system's own lists do at these
/// sizes, and four or five stations fit where one did.
///
/// The same stations, taps, context menus and favorite glow as the tiles.
/// Not a `List`: it sits inside Listen Now's scroll view, like the tiles.
struct ListenNowStationRows: View {
    let stations: [Station]
    let favoriteGlowTrigger: Int
    let favoriteGlowStationID: Station.ID?
    let onToggleFavorite: (Station) -> Void
    var removeAction: ((Station) -> StationRowAction)?
    /// Whether these are the rows the screen keeps its place by when it is
    /// resized (`keepsScrollPlace(by:)`): the directory's stations, standing
    /// in for the poster grid. Not the Recently Played rows above them.
    var keepsScrollPlace = false

    @Environment(\.playbackController) private var playback
    @Environment(\.libraryStore) private var library
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                StationRow(
                    station: station,
                    phase: playback?.phase(for: station) ?? .idle,
                    isFavorite: library?.isFavorite(station) ?? false,
                    showsCardBackground: false,
                    onTap: { playback?.toggle(station) },
                    onToggleFavorite: library.map { _ in { onToggleFavorite(station) } },
                    removeAction: removeAction?(station),
                )
                .overlay(alignment: .bottom) {
                    Divider().padding(.leading, StationRow.textLeadingInset)
                }
                .favoriteAddedGlow(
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
                // Rows decode at row size, so that is the size to warm.
                .prefetchStationArtwork(after: index, in: stations, displayScale: displayScale)
            }
        }
        .scrollPlaceTargets(isEnabled: keepsScrollPlace)
        // The artwork on the section header's margin; the row's own padding
        // is for a card it does not draw here.
        .padding(.leading, -StationRow.leadingPadding)
    }
}
