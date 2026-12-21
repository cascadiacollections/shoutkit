@testable import LibraryFeatureCore
import Testing

struct AddStationGlowTests {
    @Test func `adding a station by url plays the glow`() {
        #expect(AddStationGlow.shouldPlay(added: true, reduceMotion: false))
    }

    @Test func `a refused add does not play the glow`() {
        #expect(AddStationGlow.shouldPlay(added: false, reduceMotion: false) == false)
    }

    @Test func `reduced motion skips the glow even when adding`() {
        #expect(AddStationGlow.shouldPlay(added: true, reduceMotion: true) == false)
    }

    @Test func `reduced motion still skips the glow when the add fails`() {
        #expect(AddStationGlow.shouldPlay(added: false, reduceMotion: true) == false)
    }
}
