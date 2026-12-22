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

        @Test func `interruption during pending resume pauses output and arms auto resume`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                output.resumeSilentlyFails = true
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()],
                    output: output,
                    pausedReleaseTimeout: Self.shortTimeout,
                    resumeWatchdogTimeout: Self.shortTimeout,
                    clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                output.onStatusChange?(.playing)
                controller.pause()
                #expect(controller.state == .paused(station()))
                let pausesBeforeResume = output.pauseCount

                controller.resume()
                await expectSleeping(on: clock)

                output.onStatusChange?(.interruptionBegan)
                #expect(output.pauseCount == pausesBeforeResume + 1, "interruption must pause a pending resume")

                // Watchdog must not restart playback during the interruption,
                // while paused-release still reclaims the idle player.
                await clock.advance(by: Self.shortTimeout)
                await drainMainQueue()
                #expect(output.startedURLs.count == 1)
                #expect(output.stopCount == 1, "paused release must still run after interruption during pending resume")

                output.resumeSilentlyFails = false
                output.onStatusChange?(.interruptionEnded(shouldResume: true, otherAudioIsPlaying: false))
                await waitForStart(output, count: 2)
                output.onStatusChange?(.playing)
                #expect(controller.state == .playing(station()))
            }
        }

        @Test func `interruption during loading retires stream generation and cancels stall ceiling`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()],
                    output: output,
                    stallTimeout: Self.shortTimeout,
                    clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                let startedGeneration = output.startedStreamGenerations[0]
                #expect(controller.state == .loading(station()))

                output.onStatusChange?(.interruptionBegan)
                #expect(output.stopCount == 1)
                #expect(controller.state == .paused(station()))
                #expect(
                    controller.activeStreamGeneration != startedGeneration,
                    "interruption during loading must retire the stopped stream generation",
                )

                await clock.advance(by: Self.shortTimeout)
                await drainMainQueue()
                #expect(output.stopCount == 1)
            }
        }

        @Test func `resuming during an interruption disarms auto resume across later route loss`() async {
            let output = FakeAudioOutput()
            let controller = makeController(stations: [station()], output: output)

            controller.play(station())
            await waitForStart(output)
            output.onStatusChange?(.playing)

            output.onStatusChange?(.interruptionBegan)
            #expect(controller.state == .paused(station()))

            controller.resume()
            #expect(controller.state == .playing(station()))

            output.onStatusChange?(.routeLost)
            #expect(controller.state == .paused(station()))

            output.onStatusChange?(.interruptionEnded(shouldResume: true, otherAudioIsPlaying: false))
            #expect(controller.state == .paused(station()), "stale interruption arm must not resume onto speaker")
            #expect(output.resumeCount == 1)
        }

        @Test func `resuming after route loss clears route claim when resume fails before playing`() async {
            let output = FakeAudioOutput()
            let controller = makeController(
                stations: [station()],
                output: output,
                maxReconnectAttempts: 0,
            )

            controller.play(station())
            await waitForStart(output)
            output.onStatusChange?(.playing)

            output.onStatusChange?(.routeLost)
            #expect(controller.state == .paused(station()))

            output.resumeSilentlyFails = true
            controller.resume()
            output.onStatusChange?(.failed(.stationNotAvailable(errorCode: 404)))
            #expect(controller.state == .failed(.stationNotAvailable(errorCode: 404)))

            output.onStatusChange?(.routeAvailable)
            #expect(
                controller.state == .failed(.stationNotAvailable(errorCode: 404)),
                "route return must not revive a failed resume",
            )
            #expect(output.startedURLs.count == 1)
        }

        @Test func `paused release retires stream generation so late paused callbacks do not rearm release`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()],
                    output: output,
                    pausedReleaseTimeout: Self.shortTimeout,
                    clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                let startedGeneration = output.startedStreamGenerations[0]
                output.onStatusChange?(.playing)
                controller.pause()

                await clock.advance(by: Self.shortTimeout)
                await waitUntil { output.stopCount == 1 }
                #expect(
                    controller.activeStreamGeneration != startedGeneration,
                    "paused release must retire the stopped stream generation",
                )

                output.emit(.paused, generation: startedGeneration)
                await clock.advance(by: Self.shortTimeout)
                await drainMainQueue()
                #expect(output.stopCount == 1, "a stale paused callback must not rearm paused release")
            }
        }
    }
}
