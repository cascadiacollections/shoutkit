@testable import LibraryFeatureCore
import Testing

struct ConfirmationSparkleTests {
    @Test func `a listener confirmation plays the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: true, reduceMotion: false))
    }

    @Test func `removing a favorite does not play the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: false, reduceMotion: false) == false)
    }

    @Test func `a refused add does not play the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: false, reduceMotion: false) == false)
    }

    @Test func `reduced motion skips the sparkle even when confirming`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: true, reduceMotion: true) == false)
    }
}
