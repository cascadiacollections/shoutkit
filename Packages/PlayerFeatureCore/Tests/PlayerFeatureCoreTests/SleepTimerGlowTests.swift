@testable import PlayerFeatureCore
import Testing

struct SleepTimerGlowTests {
    @Test func `starting a sleep timer plays the glow`() {
        #expect(SleepTimerGlow.shouldPlay(started: true, reduceMotion: false))
    }

    @Test func `cancelling a sleep timer does not play the glow`() {
        #expect(SleepTimerGlow.shouldPlay(started: false, reduceMotion: false) == false)
    }

    @Test func `reduced motion skips the glow even when starting`() {
        #expect(SleepTimerGlow.shouldPlay(started: true, reduceMotion: true) == false)
    }

    @Test func `reduced motion still skips the glow when cancelling`() {
        #expect(SleepTimerGlow.shouldPlay(started: false, reduceMotion: true) == false)
    }
}
