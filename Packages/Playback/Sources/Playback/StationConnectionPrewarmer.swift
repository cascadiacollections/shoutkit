import Foundation
import os
#if canImport(Network)
    import Network
#endif

/// Warms the network path to stream hosts by opening, and at once tearing
/// down, a transport connection to each. This primes the system's
/// (process-wide) DNS cache and TCP/TLS path state, so a later real `play()` to
/// the same host may skip the cold DNS lookup.
///
/// Deliberately connection-level, not an HTTP request: no request is written,
/// so no server sends audio. Measured 2026-12-16 against local SHOUTcast v1
/// (`ICY 200 OK`), Icecast-like and well-behaved servers: 0 body bytes from
/// each, where a `HEAD` drew the 64 KiB start burst from the two that ignore
/// the method (DECISIONS.md, 2026-12-16). Entirely best-effort and
/// fire-and-forget: every failure is ignored, because the real play path does
/// its own resolution and error handling.
///
/// When it may run is ``PrewarmPolicy``'s call, per ``PrewarmTrigger``:
/// speculative warm-ups only on an unmetered, known network outside Low Power
/// Mode, at most two hosts; an intent warm-up (Siri's `warmupAudioQueue`) on
/// cellular too, one host. Low Data Mode is refused for both, on the decision
/// and on the connection. Each host then rests for the policy's cooldown.
public actor StationConnectionPrewarmer {
    /// Opens and tears down one warm-up connection; returns whether the
    /// handshake completed. Injected so tests never open sockets.
    public typealias Warm = @Sendable (PrewarmTarget, PrewarmPlan, TimeInterval) async -> Bool

    /// Shared with the playback controller's time-to-first-audio label.
    public nonisolated let ledger: PrewarmHostLedger

    private let policy: PrewarmPolicy
    private let handshakeTimeout: TimeInterval
    private let pathProvider: any NetworkPathProviding
    private let warm: Warm
    private let logger = Logger(subsystem: "ShoutKit.Playback", category: "StationConnectionPrewarmer")

    /// Injected so the Low Power Mode branch is testable; production reads the
    /// live value. Sampled per call rather than captured once, because the mode
    /// flips mid-session (the system enables it at 20%, the user toggles it).
    private let isLowPowerModeEnabled: @Sendable () -> Bool

    public init(
        policy: PrewarmPolicy = PrewarmPolicy(),
        handshakeTimeout: TimeInterval = 4,
        clock: any Clock<Duration> = ContinuousClock(),
        pathProvider: any NetworkPathProviding = StationConnectionPrewarmer.systemPathProvider,
        isLowPowerModeEnabled: @escaping @Sendable () -> Bool = StationConnectionPrewarmer.systemLowPowerMode,
        warm: @escaping Warm = StationConnectionPrewarmer.connectAndTearDown,
    ) {
        self.policy = policy
        self.handshakeTimeout = handshakeTimeout
        self.pathProvider = pathProvider
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.warm = warm
        ledger = PrewarmHostLedger(window: policy.hostCooldown, clock: clock)
    }

    /// Warms up to the policy's host limit for `trigger`, drawn from
    /// `streamURLs` in order (so the caller's ranking is honoured), skipping
    /// hosts warmed within the cooldown. One burst per call: each host gets one
    /// connection attempt, all at once, and nothing is retried.
    ///
    /// - Returns: how many distinct hosts were *attempted*, 0 when skipped.
    ///   Not a success count: a failed or timed-out handshake changes nothing
    ///   for the caller, which fires and forgets. The value makes skips testable.
    @discardableResult
    public func prewarm(streamURLs: [URL], trigger: PrewarmTrigger) async -> Int {
        let decision = policy.decision(
            for: trigger,
            path: pathProvider.currentPath,
            isLowPowerModeEnabled: isLowPowerModeEnabled(),
        )
        guard case let .warm(plan) = decision else {
            if case let .skip(reason) = decision {
                logger.debug("""
                Skipping \(trigger.rawValue, privacy: .public) prewarm: \(reason.rawValue, privacy: .public)
                """)
            }
            return 0
        }

        var seen = Set<PrewarmTarget>()
        let candidates = streamURLs
            .compactMap(PrewarmTarget.init(url:))
            .filter { seen.insert($0).inserted }
            .prefix(plan.maxHosts)
        let targets = ledger.claim(Array(candidates))
        guard targets.isEmpty == false else { return 0 }
        logger.debug("""
        Prewarming \(targets.count, privacy: .public) host(s) for \(trigger.rawValue, privacy: .public)
        """)

        await withTaskGroup(of: Void.self) { [ledger, warm, handshakeTimeout] group in
            for target in targets {
                group.addTask {
                    if await warm(target, plan, handshakeTimeout) {
                        ledger.markReady(target)
                    }
                }
            }
        }
        return targets.count
    }

    /// Whether a warm-up reached `url`'s host within the cooldown.
    public nonisolated func isHostWarm(for url: URL) -> Bool {
        ledger.isWarm(url)
    }
}

// MARK: - Network.framework glue

public extension StationConnectionPrewarmer {
    /// The process's path monitor where Network.framework exists; otherwise a
    /// provider that never knows the path, so only intent warm-ups proceed.
    static var systemPathProvider: any NetworkPathProviding {
        #if canImport(Network)
            SystemNetworkPathMonitor.shared
        #else
            UnknownNetworkPathProvider()
        #endif
    }

    /// `ProcessInfo.isLowPowerModeEnabled` where it exists (not on Linux).
    @Sendable
    static func systemLowPowerMode() -> Bool {
        #if canImport(Darwin)
            ProcessInfo.processInfo.isLowPowerModeEnabled
        #else
            false
        #endif
    }

    /// The production ``Warm``: an `NWConnection` that writes nothing and is
    /// cancelled as soon as it is ready, fails, or waits for a path the plan
    /// refuses (a cellular or Low Data Mode path leaves it `.waiting`; there is
    /// nothing to warm, so it stops rather than sit out the timeout).
    @Sendable
    static func connectAndTearDown(_ target: PrewarmTarget, plan: PrewarmPlan, timeout: TimeInterval) async -> Bool {
        #if canImport(Network)
            guard let port = NWEndpoint.Port(rawValue: target.port) else { return false }
            let parameters = NWParameters(tls: target.useTLS ? NWProtocolTLS.Options() : nil)
            parameters.prohibitConstrainedPaths = plan.prohibitsConstrainedPaths
            parameters.prohibitExpensivePaths = plan.prohibitsExpensivePaths
            let connection = NWConnection(host: NWEndpoint.Host(target.host), port: port, using: parameters)
            let queue = DispatchQueue(label: "com.cascadiacollections.holmdel.prewarm")

            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                // The state handler and the timeout can both fire; the lock makes
                // teardown-and-resume happen exactly once.
                let hasFinished = OSAllocatedUnfairLock(initialState: false)
                @Sendable func finish(reachedReady: Bool) {
                    let alreadyFinished = hasFinished.withLock { finished -> Bool in
                        defer { finished = true }
                        return finished
                    }
                    guard alreadyFinished == false else { return }
                    connection.cancel()
                    continuation.resume(returning: reachedReady)
                }

                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        finish(reachedReady: true)
                    case .failed, .cancelled, .waiting:
                        finish(reachedReady: false)
                    default:
                        break
                    }
                }
                queue.asyncAfter(deadline: .now() + timeout) { finish(reachedReady: false) }
                connection.start(queue: queue)
            }
        #else
            return false
        #endif
    }
}
