@testable import BrowseFeatureCore
import Testing

struct ConfirmationSparkleTests {
    @Test func `adding a favorite plays the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: true, reduceMotion: false))
    }

    @Test func `removing a favorite does not play the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: false, reduceMotion: false) == false)
    }

    @Test func `reduced motion skips the sparkle even when adding`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: true, reduceMotion: true) == false)
    }
}
