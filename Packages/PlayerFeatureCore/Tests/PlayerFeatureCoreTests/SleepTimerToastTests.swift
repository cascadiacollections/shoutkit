@testable import PlayerFeatureCore
import Testing

struct SleepTimerToastTests {
    @Test func `starting a sleep timer shows the toast`() {
        #expect(SleepTimerToast.shouldShow(started: true))
    }

    @Test func `cancelling a sleep timer does not show the toast`() {
        #expect(SleepTimerToast.shouldShow(started: false) == false)
    }

    @Test func `the toast names the duration the listener chose`() {
        #expect(SleepTimerToast.message(minutes: 30) == "Sleep timer set for 30 min")
        #expect(SleepTimerToast.message(minutes: 15) == "Sleep timer set for 15 min")
        #expect(SleepTimerToast.message(minutes: 60) == "Sleep timer set for 60 min")
    }
}
