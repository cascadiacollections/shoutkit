import DesignSystem
import Persistence
import PlayerFeatureCore
import Pow
import RadioDirectory
import SwiftUI

/// The Now Playing favorite heart, split out of ``NowPlayingView``.
///
/// A real seam: the heart is the only control that talks to the library.
/// The trigger is a tap counter, not `isFavorite`, so a station change or an
/// iCloud reload cannot replay the glow. List rows use the same rule in their
/// own feature packages; DesignSystem still does not import Pow.
extension NowPlayingView {
    /// Placed by `transportControls` in `NowPlayingView.swift`.
    @ViewBuilder
    func favoriteButton(station: Station) -> some View {
        if let library {
            let isFavorite = library.isFavorite(station)
            favoriteControl(isFavorite: isFavorite) {
                let becameFavorite = library.toggleFavorite(station)
                if FavoriteGlow.shouldPlay(becameFavorite: becameFavorite, reduceMotion: reduceMotion) {
                    favoriteGlowTrigger += 1
                }
            }
            .buttonBorderShape(.circle)
            .glassEffectID(TransportGlassID.favorite, in: transportGlass)
            .tint(.white)
            .changeEffect(
                .glow(color: favoriteAccent),
                value: favoriteGlowTrigger,
                isEnabled: reduceMotion == false,
            )
            .confirmationSparkle(
                trigger: favoriteGlowTrigger,
                color: favoriteAccent,
                reduceMotion: reduceMotion,
            )
            .accessibilityLabel(isFavorite ? "Remove favorite" : "Add favorite")
        } else {
            Color.clear.frame(width: 44, height: 44)
        }
    }

    /// Saved is a filled control, not a filled glyph: a red heart on a white
    /// disc, where unsaved is a white outline on clear glass.
    ///
    /// Both used to be white hearts on the same glass, one outlined and one
    /// filled, which at a glance were the same control, and disagreed with
    /// the lists, where saved is red. Red on the glass itself was tried first
    /// and sat under 3:1 on a warm backdrop; on white it holds whatever is
    /// behind the sheet, and the disc is the same "on" the play button uses.
    ///
    /// One button whose glass changes, not one button per state. Two were
    /// tried (`.glassProminent` and `.glass` in an `if`): toggling replaced
    /// the view VoiceOver was focused on, so focus left the heart and the new
    /// state was never read out.
    private func favoriteControl(isFavorite: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            favoriteGlyph(isFavorite ? "heart.fill" : "heart")
                .foregroundStyle(isFavorite ? AnyShapeStyle(Color.shoutKitSavedHeart) : AnyShapeStyle(.tint))
        }
        .buttonStyle(.glass(isFavorite ? .regular.tint(.white) : .regular))
    }

    private func favoriteGlyph(_ name: String) -> some View {
        Image(systemName: name)
            .font(.title2)
            // The same footprint as the sleep control beside it; the heart
            // was the smallest target in the row.
            .frame(minWidth: 44, minHeight: 44)
    }

    /// Artwork accent when the palette has loaded; otherwise the highlight
    /// the list hearts use.
    private var favoriteAccent: Color {
        artworkAccent ?? .shoutKitHighlight
    }
}
