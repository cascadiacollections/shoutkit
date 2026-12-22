import Clocks
import Foundation
@testable import Playback
import Synchronization
import Testing

/// A path the test sets.
private final class FakePath: NetworkPathProviding {
    private let path: Mutex<NetworkPathSnapshot?>

    init(_ path: NetworkPathSnapshot?) {
        self.path = Mutex(path)
    }

    var currentPath: NetworkPathSnapshot? {
        path.withLock { $0 }
    }
}

/// Records every warm-up the prewarmer asks for instead of opening a socket.
private final class WarmRecorder: Sendable {
    private let calls = Mutex<[(PrewarmTarget, PrewarmPlan)]>([])
    let reachesReady: Bool

    init(reachesReady: Bool = true) {
        self.reachesReady = reachesReady
    }

    var hosts: [String] {
        calls.withLock { $0.map(\.0.host) }
    }

    var plans: [PrewarmPlan] {
        calls.withLock { $0.map(\.1) }
    }

    var warm: StationConnectionPrewarmer.Warm {
        { [self] target, plan, _ in
            calls.withLock { $0.append((target, plan)) }
            return reachesReady
        }
    }
}

private let wifi = NetworkPathSnapshot(isSatisfied: true, isExpensive: false, isConstrained: false)
private let cellular = NetworkPathSnapshot(isSatisfied: true, isExpensive: true, isConstrained: false)
private let lowDataMode = NetworkPathSnapshot(isSatisfied: true, isExpensive: false, isConstrained: true)
private let offline = NetworkPathSnapshot(isSatisfied: false, isExpensive: false, isConstrained: false)

private func urls(_ hosts: String...) -> [URL] {
    hosts.compactMap { URL(string: "https://\($0)/stream") }
}

private func makePrewarmer(
    path: NetworkPathSnapshot?,
    lowPower: Bool = false,
    recorder: WarmRecorder,
    clock: any Clock<Duration> = ContinuousClock(),
) -> StationConnectionPrewarmer {
    StationConnectionPrewarmer(
        handshakeTimeout: 0.01,
        clock: clock,
        pathProvider: FakePath(path),
        isLowPowerModeEnabled: { lowPower },
        warm: recorder.warm,
    )
}

struct StationConnectionPrewarmerTests {
    @Test(arguments: PrewarmTrigger.allCases)
    func `low power mode skips prewarming entirely`(trigger: PrewarmTrigger) async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: wifi, lowPower: true, recorder: recorder)

        let warmed = await prewarmer.prewarm(streamURLs: urls("a.example", "b.example"), trigger: trigger)

        // Zero, not "fewer": conserving means not spending the radio at all.
        #expect(warmed == 0)
        #expect(recorder.hosts.isEmpty)
    }

    @Test func `no UR ls is A no op`() async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: wifi, recorder: recorder)

        #expect(await prewarmer.prewarm(streamURLs: [], trigger: .speculative) == 0)
        #expect(recorder.hosts.isEmpty)
    }

    @Test func `unusable UR ls are dropped before any connection is attempted`() async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: wifi, recorder: recorder)

        // A file URL has no host, so no target can be built.
        let warmed = await prewarmer.prewarm(
            streamURLs: [URL(fileURLWithPath: "/tmp/not-a-stream")], trigger: .userIntent,
        )

        #expect(warmed == 0)
        #expect(recorder.hosts.isEmpty)
    }

    @Test func `speculative warm ups touch two hosts and refuse metered paths`() async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: wifi, recorder: recorder)

        let warmed = await prewarmer.prewarm(
            streamURLs: urls("a.example", "A.example", "b.example", "c.example", "d.example"),
            trigger: .speculative,
        )

        // Five URLs, four distinct hosts (case folded), two warmed, in order.
        #expect(warmed == 2)
        #expect(recorder.hosts.sorted() == ["a.example", "b.example"])
        #expect(recorder.plans.allSatisfy { $0.prohibitsExpensivePaths && $0.prohibitsConstrainedPaths })
    }

    @Test(arguments: [cellular, lowDataMode, offline, nil] as [NetworkPathSnapshot?])
    func `speculative warm ups skip any network that is not known and unmetered`(path: NetworkPathSnapshot?) async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: path, recorder: recorder)

        #expect(await prewarmer.prewarm(streamURLs: urls("a.example"), trigger: .speculative) == 0)
        #expect(recorder.hosts.isEmpty)
    }

    @Test(arguments: [wifi, cellular, nil] as [NetworkPathSnapshot?])
    func `intent warm ups warm the one target host and always refuse low data mode`(
        path: NetworkPathSnapshot?,
    ) async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: path, recorder: recorder)

        let warmed = await prewarmer.prewarm(streamURLs: urls("a.example", "b.example"), trigger: .userIntent)

        #expect(warmed == 1)
        #expect(recorder.hosts == ["a.example"])
        #expect(recorder.plans == [PrewarmPlan(maxHosts: 1, prohibitsExpensivePaths: false)])
        let everyPlanRefusesLowDataMode = recorder.plans.allSatisfy(\.prohibitsConstrainedPaths)
        #expect(everyPlanRefusesLowDataMode)
    }

    @Test(arguments: [lowDataMode, offline])
    func `intent warm ups skip low data mode and no network`(path: NetworkPathSnapshot) async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: path, recorder: recorder)

        #expect(await prewarmer.prewarm(streamURLs: urls("a.example"), trigger: .userIntent) == 0)
        #expect(recorder.hosts.isEmpty)
    }

    @Test func `a host rests for sixty seconds after a warm up`() async {
        let recorder = WarmRecorder()
        let clock = TestClock()
        let prewarmer = makePrewarmer(path: wifi, recorder: recorder, clock: clock)

        #expect(await prewarmer.prewarm(streamURLs: urls("a.example"), trigger: .userIntent) == 1)
        await clock.advance(by: .seconds(59))
        // Same host under either trigger, and a second host alongside: only the new one goes.
        #expect(await prewarmer.prewarm(streamURLs: urls("a.example"), trigger: .userIntent) == 0)
        #expect(await prewarmer.prewarm(streamURLs: urls("a.example", "b.example"), trigger: .speculative) == 1)
        await clock.advance(by: .seconds(1))
        #expect(await prewarmer.prewarm(streamURLs: urls("a.example"), trigger: .userIntent) == 1)

        #expect(recorder.hosts == ["a.example", "b.example", "a.example"])
    }

    @Test func `overlapping calls warm a host once`() async {
        let recorder = WarmRecorder()
        let prewarmer = makePrewarmer(path: wifi, recorder: recorder)

        async let first = prewarmer.prewarm(streamURLs: urls("a.example"), trigger: .userIntent)
        async let second = prewarmer.prewarm(streamURLs: urls("a.example"), trigger: .userIntent)
        let total = await first + second

        #expect(total == 1)
        #expect(recorder.hosts == ["a.example"])
    }

    @Test func `a host is warm only after a handshake completes and only within the window`() async throws {
        let clock = TestClock()
        let ready = makePrewarmer(path: wifi, recorder: WarmRecorder(reachesReady: true), clock: clock)
        let failed = makePrewarmer(path: wifi, recorder: WarmRecorder(reachesReady: false), clock: clock)
        let url = try #require(URL(string: "https://a.example/stream?token=secret"))
        let samePortOtherPath = try #require(URL(string: "https://A.example:443/other.aac"))
        let plainHTTP = try #require(URL(string: "http://a.example/stream"))

        #expect(ready.isHostWarm(for: url) == false)
        await ready.prewarm(streamURLs: [url], trigger: .userIntent)
        await failed.prewarm(streamURLs: [url], trigger: .userIntent)

        #expect(ready.isHostWarm(for: samePortOtherPath))
        #expect(ready.isHostWarm(for: plainHTTP) == false)
        #expect(failed.isHostWarm(for: url) == false)
        await clock.advance(by: .seconds(60))
        #expect(ready.isHostWarm(for: url) == false)
    }
}

struct PrewarmPolicyTests {
    private let policy = PrewarmPolicy()

    @Test func `defaults are two speculative hosts one intent host and a sixty second cooldown`() {
        #expect(policy.speculativeMaxHosts == 2)
        #expect(policy.intentMaxHosts == 1)
        #expect(policy.hostCooldown == .seconds(60))
    }

    private struct Row {
        let trigger: PrewarmTrigger
        let path: NetworkPathSnapshot?
        let lowPower: Bool
        let expected: PrewarmDecision

        init(
            _ trigger: PrewarmTrigger,
            _ path: NetworkPathSnapshot?,
            lowPower: Bool = false,
            _ expected: PrewarmDecision,
        ) {
            self.trigger = trigger
            self.path = path
            self.lowPower = lowPower
            self.expected = expected
        }
    }

    private static let speculative = PrewarmDecision.warm(PrewarmPlan(maxHosts: 2, prohibitsExpensivePaths: true))
    private static let intent = PrewarmDecision.warm(PrewarmPlan(maxHosts: 1, prohibitsExpensivePaths: false))

    @Test func `the gating table`() {
        let rows: [Row] = [
            Row(.speculative, wifi, Self.speculative),
            Row(.speculative, cellular, .skip(.expensiveNetwork)),
            Row(.speculative, lowDataMode, .skip(.constrainedNetwork)),
            Row(.speculative, offline, .skip(.noNetwork)),
            Row(.speculative, nil, .skip(.unknownNetwork)),
            Row(.speculative, wifi, lowPower: true, .skip(.lowPowerMode)),
            Row(.userIntent, wifi, Self.intent),
            Row(.userIntent, cellular, Self.intent),
            Row(.userIntent, lowDataMode, .skip(.constrainedNetwork)),
            Row(.userIntent, offline, .skip(.noNetwork)),
            Row(.userIntent, nil, Self.intent),
            Row(.userIntent, cellular, lowPower: true, .skip(.lowPowerMode)),
        ]
        for row in rows {
            let decision = policy.decision(for: row.trigger, path: row.path, isLowPowerModeEnabled: row.lowPower)
            #expect(decision == row.expected, "\(row.trigger) \(String(describing: row.path?.kind)) \(row.lowPower)")
        }
    }

    @Test func `low data mode outranks cellular and no network outranks both`() {
        let both = NetworkPathSnapshot(isSatisfied: true, isExpensive: true, isConstrained: true)
        #expect(both.kind == .constrained)
        #expect(NetworkPathSnapshot(isSatisfied: false, isExpensive: true, isConstrained: true).kind == .none)
        #expect(cellular.kind == .expensive)
        #expect(wifi.kind == .unmetered)
    }

    @Test func `targets default the port by scheme and fold host case`() throws {
        let secure = try #require(urls("Radio.Example").first.flatMap(PrewarmTarget.init(url:)))
        let explicit = try #require(URL(string: "https://radio.example:443/x"))
        let plainURL = try #require(URL(string: "http://radio.example:8000/live"))
        let plain = try #require(PrewarmTarget(url: plainURL))
        #expect(secure == PrewarmTarget(url: explicit))
        #expect(secure.port == 443 && secure.useTLS)
        #expect(plain.port == 8000 && plain.useTLS == false)
    }

    @Test(arguments: [
        "ftp://radio.example/stream",
        "file://localhost/tmp/not-a-stream",
        "holmdel://station?id=1",
        "rtsp://radio.example/live",
    ])
    func `targets reject non-HTTP schemes even when a host is present`(rawURL: String) throws {
        let url = try #require(URL(string: rawURL))
        #expect(PrewarmTarget(url: url) == nil)
    }
}
