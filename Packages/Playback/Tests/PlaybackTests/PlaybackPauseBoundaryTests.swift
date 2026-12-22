import Clocks
import ConcurrencyExtras
import Foundation
@testable import Playback
import RadioDirectory
import Testing

// Regression tests for pause and route-loss boundaries while buffering or
// awaiting a resume acknowledgement.

extension MainSerialExecutorTests {
    @MainActor
    struct PlaybackPauseBoundaryTests {
        private static let shortTimeout: Duration = .milliseconds(50)

        @Test func `pause during buffering cancels stall ceiling before async pause lands`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                output.pauseIsAsynchronous = true
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()],
                    output: output,
                    stallTimeout: Self.shortTimeout,
                    maxReconnectAttempts: 0,
                    clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                output.onStatusChange?(.buffering)
                await expectSleeping(on: clock)

                controller.pause()
                await clock.advance(by: Self.shortTimeout)
                await drainMainQueue()

                #expect(output.stopCount == 0, "pause must cancel the stall ceiling")
                output.onStatusChange?(.paused)
                #expect(controller.state == .paused(station()))
            }
        }

        @Test func `route loss during buffering cancels stall ceiling before async pause lands`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                output.pauseIsAsynchronous = true
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()],
                    output: output,
                    stallTimeout: Self.shortTimeout,
                    maxReconnectAttempts: 0,
                    clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                output.onStatusChange?(.buffering)
                await expectSleeping(on: clock)

                output.onStatusChange?(.routeLost)
                await clock.advance(by: Self.shortTimeout)
                await drainMainQueue()

                #expect(output.stopCount == 0, "route loss must cancel the stall ceiling")
                output.onStatusChange?(.paused)
                #expect(controller.state == .paused(station()))

                output.onStatusChange?(.routeAvailable)
                #expect(output.resumeCount == 1)
                #expect(controller.state == .playing(station()))
            }
        }

        @Test func `route loss during pending resume cancels watchdog and suppresses speaker playback`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                output.resumeSilentlyFails = true
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()],
                    output: output,
                    resumeWatchdogTimeout: Self.shortTimeout,
                    clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                output.onStatusChange?(.playing)
                controller.pause()
                #expect(controller.state == .paused(station()))

                controller.resume()
                await expectSleeping(on: clock)

                output.onStatusChange?(.routeLost)
                await clock.advance(by: Self.shortTimeout)
                await drainMainQueue()

                #expect(output.startedURLs.count == 1, "watchdog must not restart playback onto the speaker")
                #expect(output.stopCount == 0)
                #expect(controller.state == .paused(station()))

                output.resumeSilentlyFails = false
                output.onStatusChange?(.routeAvailable)
                #expect(controller.state == .playing(station()))
            }
        }
    }
}
