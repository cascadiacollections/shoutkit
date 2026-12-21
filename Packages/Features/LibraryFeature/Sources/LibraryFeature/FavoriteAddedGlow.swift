import DesignSystem
import Pow
import SwiftUI

extension View {
    /// Brief highlight-colored glow after the listener adds a favorite.
    /// `isEnabled` is per-station so a shared tap counter cannot light every
    /// row, and Reduce Motion disables the effect even if a trigger slipped
    /// through.
    func favoriteAddedGlow(
        trigger: Int,
        isTarget: Bool,
        reduceMotion: Bool,
    ) -> some View {
        changeEffect(
            .glow(color: .shoutKitHighlight),
            value: trigger,
            isEnabled: isTarget && reduceMotion == false,
        )
    }
}
