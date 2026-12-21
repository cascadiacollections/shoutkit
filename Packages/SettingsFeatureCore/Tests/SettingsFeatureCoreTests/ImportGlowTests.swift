@testable import SettingsFeatureCore
import Testing

struct ImportGlowTests {
    @Test func `importing new favorites plays the glow`() {
        #expect(ImportGlow.shouldPlay(addedCount: 2, reduceMotion: false))
    }

    @Test func `an import that adds nothing does not play the glow`() {
        #expect(ImportGlow.shouldPlay(addedCount: 0, reduceMotion: false) == false)
    }

    @Test func `reduced motion skips the glow even when favorites are added`() {
        #expect(ImportGlow.shouldPlay(addedCount: 1, reduceMotion: true) == false)
    }

    @Test func `reduced motion still skips the glow when nothing is added`() {
        #expect(ImportGlow.shouldPlay(addedCount: 0, reduceMotion: true) == false)
    }
}
