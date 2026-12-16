import Clocks
import ConcurrencyExtras
import Foundation
@testable import Playback
import RadioDirectory
import Testing

// A live end shortly after the stream reached `.playing` spends the reconnect
// budget; only a stream that then stays up for `stablePlaybackWindow` (30 s)
// earns it back. Before, reaching `.playing` refilled it, so a station that
// hangs up a few seconds after every rejoin was retried forever.

extension MainSerialExecutorTests {
    @MainActor
    struct PlaybackReconnectBudgetTests {
        private static let fastDelay: Duration = .milliseconds(10)

        @Test func `a stream that drops soon after each rejoin spends one budget`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()], output: output,
                    maxReconnectAttempts: 3, reconnectBaseDelay: Self.fastDelay, clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                // The station takes every rejoin, plays a few seconds, then hangs
                // up. Reaching `.playing` used to refill the budget, so this
                // retried forever.
                for attempt in 1 ... 3 {
                    output.onStatusChange?(.playing)
                    await clock.advance(by: .seconds(5))
                    output.onStatusChange?(.failed(.streamFailed("hang up")))
                    #expect(controller.isReconnecting)
                    await clock.advance(by: Self.fastDelay * (1 << (attempt - 1)))
                    await waitUntil { output.startedURLs.count == attempt + 1 }
                }
                output.onStatusChange?(.playing)
                await clock.advance(by: .seconds(5))
                output.onStatusChange?(.failed(.streamFailed("hang up")))

                #expect(controller.isReconnecting == false)
                #expect(controller.state == .failed(.streamFailed("hang up")))
                #expect(output.startedURLs.count == 4, "three rejoins, then the budget is spent")
            }
        }

        @Test func `a drop after the stream stayed up gets a fresh budget`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let controller = makeController(
                    stations: [station()], output: output,
                    maxReconnectAttempts: 1, reconnectBaseDelay: Self.fastDelay, clock: clock,
                )

                controller.play(station())
                await waitForStart(output)
                output.onStatusChange?(.playing)
                output.onStatusChange?(.failed(.streamFailed("drop"))) // spends the one attempt
                await clock.advance(by: Self.fastDelay)
                await waitUntil { output.startedURLs.count == 2 }

                // Up for 29 s is not long enough to earn the attempt back.
                output.onStatusChange?(.playing)
                await clock.advance(by: .seconds(29))
                output.onStatusChange?(.failed(.streamFailed("drop")))
                #expect(controller.isReconnecting == false)
                #expect(controller.state == .failed(.streamFailed("drop")))

                // Retry, then 30 s up: the next drop reconnects again.
                controller.resume()
                await waitForStart(output, count: 3)
                output.onStatusChange?(.playing)
                output.onStatusChange?(.failed(.streamFailed("drop"))) // spends it again
                await clock.advance(by: Self.fastDelay)
                await waitUntil { output.startedURLs.count == 4 }
                output.onStatusChange?(.playing)
                await clock.advance(by: .seconds(30))
                output.onStatusChange?(.failed(.streamFailed("drop")))
                #expect(controller.isReconnecting)
            }
        }
    }
}
