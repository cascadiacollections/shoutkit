@testable import LibraryFeatureCore
import Testing

struct FavoriteGlowTests {
    @Test func `adding a favorite plays the glow`() {
        #expect(FavoriteGlow.shouldPlay(becameFavorite: true, reduceMotion: false))
    }

    @Test func `removing a favorite does not play the glow`() {
        #expect(FavoriteGlow.shouldPlay(becameFavorite: false, reduceMotion: false) == false)
    }

    @Test func `reduced motion skips the glow even when adding`() {
        #expect(FavoriteGlow.shouldPlay(becameFavorite: true, reduceMotion: true) == false)
    }

    @Test func `reduced motion still skips the glow when removing`() {
        #expect(FavoriteGlow.shouldPlay(becameFavorite: false, reduceMotion: true) == false)
    }
}
