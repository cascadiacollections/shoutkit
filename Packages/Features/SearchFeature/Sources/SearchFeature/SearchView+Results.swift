import DesignSystem
import Persistence
import Playback
import RadioDirectory
import SearchFeatureCore
import SwiftUI

/// Search results, split out of ``SearchView`` so the glow on a newly
/// favorited row has a home that stays under SwiftLint's `file_length`.
extension SearchView {
    /// Results are plain rows on the canvas with a hairline between them, the
    /// way the system's own search results are. Each used to be its own filled
    /// card with a gap, while Favorites drew the same row inside a grouped
    /// list: two shapes for one row, and the cards cost a result per screen.
    /// A 64 pt pitch (52 pt of artwork in 6 pt of padding) fits nine.
    func resultsList(_ stations: [Station]) -> some View {
        LazyVGrid(columns: ShoutKitLayout.stationColumns, spacing: 0) {
            ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                StationRow(
                    station: station,
                    phase: playback?.phase(for: station) ?? .idle,
                    isFavorite: library?.isFavorite(station) ?? false,
                    showsCardBackground: false,
                    onTap: { playback?.toggle(station) },
                    onToggleFavorite: library.map { _ in { toggleFavorite(station) } },
                )
                // The height of the grid's row first: two columns of rows at
                // the accessibility sizes are not all one height, and a
                // shorter one drew its hairline above its neighbour's.
                .frame(maxHeight: .infinity, alignment: .top)
                // Under the row, starting where the text does, as a list's
                // separators do. An overlay, so it adds nothing to the pitch.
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
                .prefetchStationArtwork(after: index, in: stations, displayScale: displayScale)
            }
        }
        .scrollPlaceTargets()
        // The artwork on the margin the search field and Filters are on. The
        // row's own padding is for the card it does not draw here.
        .padding(.leading, -StationRow.leadingPadding)
    }

    /// Toggles a favorite from a context menu or VoiceOver action. The glow
    /// fires only when that tap added a favorite.
    func toggleFavorite(_ station: Station) {
        guard let library else { return }
        let becameFavorite = library.toggleFavorite(station)
        if FavoriteGlow.shouldPlay(becameFavorite: becameFavorite, reduceMotion: reduceMotion) {
            favoriteGlowStationID = station.id
            favoriteGlowTrigger += 1
        }
    }
}
