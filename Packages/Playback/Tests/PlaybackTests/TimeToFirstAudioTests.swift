import Clocks
import ConcurrencyExtras
import Foundation
@testable import Playback
import RadioDirectory
import Testing

struct TimeToFirstAudioBucketTests {
    @Test(arguments: [
        (0, "<0.5s"), (499, "<0.5s"), (500, "0.5-1s"), (999, "0.5-1s"), (1000, "1-2s"),
        (2000, "2-3s"), (3499, "3-5s"), (5000, "5-10s"), (9999, "5-10s"), (10000, ">=10s"), (600_000, ">=10s"),
    ])
    func `buckets have inclusive lower bounds`(milliseconds: Int, label: String) {
        #expect(TimeToFirstAudioBucket(.milliseconds(milliseconds)).rawValue == label)
    }

    @Test func `redacted fields are fixed vocabulary only`() {
        let sample = TimeToFirstAudioSample(
            trigger: .appIntent, hostWasWarm: true, network: .expensive, duration: .milliseconds(1234),
        )
        #expect(sample.redactedFields == [
            "trigger": "appIntent", "hostWarm": "true", "network": "expensive", "ttfa": "1-2s",
        ])
    }

    @Test func `every redacted value comes from a closed set`() {
        let allowed = Set(PlayTrigger.allCases.map(\.rawValue))
            .union(NetworkKind.allCases.map(\.rawValue))
            .union(TimeToFirstAudioBucket.allCases.map(\.rawValue))
            .union(["true", "false"])
        for trigger in PlayTrigger.allCases {
            for network in NetworkKind.allCases {
                for milliseconds in [0, 700, 1500, 2500, 4000, 7000, 20000] {
                    let sample = TimeToFirstAudioSample(
                        trigger: trigger, hostWasWarm: milliseconds > 2000, network: network,
                        duration: .milliseconds(milliseconds),
                    )
                    #expect(Set(sample.redactedFields.values).isSubset(of: allowed))
                }
            }
        }
    }
}

/// Collects what the controller reports.
@MainActor
private final class SampleSink {
    var samples: [TimeToFirstAudioSample] = []
    var askedAbout: [URL] = []
}

@MainActor
private final class NetworkBox {
    var kind = NetworkKind.unmetered
}

private let tokenStation = Station(
    id: "tok",
    name: "Token FM",
    genre: "Indie",
    listenerCount: 0,
    preferredStreamURL: URL(string: "https://cdn.example/live.aac?token=secret"),
)

extension MainSerialExecutorTests {
    @MainActor
    struct TimeToFirstAudioControllerTests {
        private func makeMeasuredController(
            output: FakeAudioOutput,
            clock: TestClock<Duration>,
            sink: SampleSink,
            network: NetworkKind = .expensive,
            warm: Bool = true,
        ) -> PlaybackController {
            let controller = makeController(stations: [tokenStation, station()], output: output, clock: clock)
            controller.timeToFirstAudio = TimeToFirstAudioHooks(
                networkKind: { network },
                isHostWarm: { url in
                    sink.askedAbout.append(url)
                    return warm
                },
                report: { sink.samples.append($0) },
            )
            return controller
        }

        @Test func `a play is measured from the request to playing on the controller clock`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let sink = SampleSink()
                let controller = makeMeasuredController(output: output, clock: clock, sink: sink)

                controller.play(tokenStation, trigger: .carPlay)
                await waitForStart(output)
                await clock.advance(by: .milliseconds(2500))
                output.emit(.buffering)
                #expect(sink.samples.isEmpty)
                output.emit(.playing)

                #expect(sink.samples == [TimeToFirstAudioSample(
                    trigger: .carPlay, hostWasWarm: true, network: .expensive, duration: .milliseconds(2500),
                )])
                #expect(sink.samples.first?.bucket == .twoToThreeSeconds)
                // Warmth is asked about the resolved stream, once.
                #expect(sink.askedAbout.map(\.absoluteString) == ["https://cdn.example/live.aac?token=secret"])
            }
        }

        @Test func `only the first playing after a request is reported`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let sink = SampleSink()
                let controller = makeMeasuredController(output: output, clock: clock, sink: sink, warm: false)

                controller.play(station())
                await waitForStart(output)
                output.emit(.playing)
                // A rebuffer that recovers is not a new request.
                output.emit(.buffering)
                await clock.advance(by: .seconds(4))
                output.emit(.playing)

                #expect(sink.samples.count == 1)
                #expect(sink.samples.first?.trigger == .tap)
                #expect(sink.samples.first?.hostWasWarm == false)
                #expect(sink.samples.first?.duration == .zero)
            }
        }

        @Test func `a request abandoned before audio reports nothing`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let sink = SampleSink()
                let controller = makeMeasuredController(output: output, clock: clock, sink: sink)

                controller.play(station(), trigger: .link)
                await waitForStart(output)
                controller.pause()
                controller.resume()
                output.emit(.playing)

                #expect(sink.samples.isEmpty)
            }
        }

        @Test func `the network kind is read when the request is made`() async {
            await withMainSerialExecutor {
                let output = FakeAudioOutput()
                let clock = TestClock()
                let sink = SampleSink()
                let network = NetworkBox()
                let controller = makeController(stations: [station()], output: output, clock: clock)
                controller.timeToFirstAudio = TimeToFirstAudioHooks(
                    networkKind: { network.kind },
                    report: { sink.samples.append($0) },
                )

                controller.play(station(), trigger: .watch)
                network.kind = .constrained
                await waitForStart(output)
                output.emit(.playing)

                #expect(sink.samples.map(\.network) == [.unmetered])
                #expect(sink.samples.map(\.trigger) == [.watch])
            }
        }
    }
}
