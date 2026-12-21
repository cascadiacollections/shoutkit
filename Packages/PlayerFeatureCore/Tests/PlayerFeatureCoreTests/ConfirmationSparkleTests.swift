@testable import PlayerFeatureCore
import Testing

struct ConfirmationSparkleTests {
    @Test func `a listener confirmation plays the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: true, reduceMotion: false))
    }

    @Test func `removing a favorite does not play the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: false, reduceMotion: false) == false)
    }

    @Test func `cancelling a sleep timer does not play the sparkle`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: false, reduceMotion: false) == false)
    }

    @Test func `reduced motion skips the sparkle even when confirming`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: true, reduceMotion: true) == false)
    }

    @Test func `reduced motion still skips the sparkle when nothing was confirmed`() {
        #expect(ConfirmationSparkle.shouldPlay(confirmed: false, reduceMotion: true) == false)
    }
}
