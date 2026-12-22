import Foundation

// The rules for when ``StationConnectionPrewarmer`` may spend the radio, kept
// free of Network.framework so they run (and are tested) on every platform,
// Linux included. The NWPathMonitor and NWConnection glue that feeds and acts
// on them is in NetworkPathProvider.swift and StationConnectionPrewarmer.swift.

/// Why a warm-up was asked for. The two get different rules because they
/// spend the listener's data for different reasons.
public enum PrewarmTrigger: String, Sendable, CaseIterable {
    /// The app is guessing which station comes next (none does this today;
    /// launch prewarming was deleted on 2026-11-20). Skipped on any network
    /// that costs the listener something and in Low Power Mode, and capped at
    /// ``PrewarmPolicy/speculativeMaxHosts`` hosts.
    case speculative
    /// The listener asked for a station and audio is about to start, such as
    /// Siri's `warmupAudioQueue` that precedes `playAudio`. The play connects
    /// to this host whatever the warm-up does, so a cellular network does not
    /// stop it; Low Data Mode still does. One host.
    case userIntent
}

/// What the network costs the listener, as the app sees it when it decides.
public enum NetworkKind: String, Sendable, CaseIterable {
    /// Wi-Fi or wired, not in Low Data Mode.
    case unmetered
    /// Cellular, or Wi-Fi from a personal hotspot (`NWPath.isExpensive`).
    case expensive
    /// Low Data Mode is on for this network (`NWPath.isConstrained`).
    case constrained
    /// No usable path.
    case none
    /// No path update has arrived yet, or the platform has no path monitor.
    case unknown
}

/// A platform-free copy of the parts of `NWPath` the policy reads.
public struct NetworkPathSnapshot: Sendable, Equatable {
    public var isSatisfied: Bool
    public var isExpensive: Bool
    public var isConstrained: Bool

    public init(isSatisfied: Bool, isExpensive: Bool, isConstrained: Bool) {
        self.isSatisfied = isSatisfied
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
    }

    /// Low Data Mode outranks cellular: it is the listener saying "spend less"
    /// about this network, whatever it is.
    public var kind: NetworkKind {
        if isSatisfied == false {
            return .none
        }
        if isConstrained {
            return .constrained
        }
        return isExpensive ? .expensive : .unmetered
    }
}

/// Where the prewarmer reads the current network path from. Injected so the
/// policy can be driven by a fake in tests and on platforms without
/// Network.framework.
public protocol NetworkPathProviding: Sendable {
    /// The latest path, or `nil` before the first update arrives.
    var currentPath: NetworkPathSnapshot? { get }
}

/// The provider for platforms without Network.framework: the path is never known.
public struct UnknownNetworkPathProvider: NetworkPathProviding {
    public init() {}

    public var currentPath: NetworkPathSnapshot? {
        nil
    }
}

/// Why a warm-up did not happen. Logged, and returned so tests can tell the
/// reasons apart.
public enum PrewarmSkipReason: String, Sendable, Equatable {
    case lowPowerMode
    case expensiveNetwork
    case constrainedNetwork
    case noNetwork
    /// Only speculative warm-ups wait for a known path.
    case unknownNetwork
}

/// How one warm-up call may connect.
public struct PrewarmPlan: Sendable, Equatable {
    /// Distinct hosts this call may warm, in the caller's order.
    public var maxHosts: Int
    /// Refuse cellular and hotspot paths on the connection itself, so a path
    /// that changes between the decision and the connect still can't be used.
    public var prohibitsExpensivePaths: Bool
    /// Refuse Low Data Mode paths on the connection itself. Always true: a
    /// warm-up is never worth spending data the listener asked to save. This
    /// is `NWParameters.prohibitConstrainedPaths`, the connection-level twin
    /// of `URLSessionConfiguration.allowsConstrainedNetworkAccess = false`.
    public var prohibitsConstrainedPaths: Bool

    public init(maxHosts: Int, prohibitsExpensivePaths: Bool, prohibitsConstrainedPaths: Bool = true) {
        self.maxHosts = maxHosts
        self.prohibitsExpensivePaths = prohibitsExpensivePaths
        self.prohibitsConstrainedPaths = prohibitsConstrainedPaths
    }
}

public enum PrewarmDecision: Sendable, Equatable {
    case skip(PrewarmSkipReason)
    case warm(PrewarmPlan)
}

/// The gating rules. See DECISIONS.md, 2026-12-16 (prewarm gating), for the table.
public struct PrewarmPolicy: Sendable, Equatable {
    /// Hosts a speculative warm-up may touch per call.
    public var speculativeMaxHosts: Int
    /// Hosts an intent warm-up may touch per call: the one about to play.
    public var intentMaxHosts: Int
    /// How long a host is left alone after a warm-up was attempted, and how
    /// long a successful warm-up counts as "warm" for time-to-first-audio.
    public var hostCooldown: Duration

    public init(speculativeMaxHosts: Int = 2, intentMaxHosts: Int = 1, hostCooldown: Duration = .seconds(60)) {
        self.speculativeMaxHosts = speculativeMaxHosts
        self.intentMaxHosts = intentMaxHosts
        self.hostCooldown = hostCooldown
    }

    public func decision(
        for trigger: PrewarmTrigger,
        path: NetworkPathSnapshot?,
        isLowPowerModeEnabled: Bool,
    ) -> PrewarmDecision {
        // Low Power Mode skips both: the intent warm-up opens a second
        // connection beside the one the play opens anyway, which is the kind
        // of spend the mode asks apps to drop.
        if isLowPowerModeEnabled {
            return .skip(.lowPowerMode)
        }
        switch (trigger, path?.kind ?? .unknown) {
        case (_, .none):
            return .skip(.noNetwork)
        case (_, .constrained):
            return .skip(.constrainedNetwork)
        case (.speculative, .expensive):
            return .skip(.expensiveNetwork)
        case (.speculative, .unknown):
            return .skip(.unknownNetwork)
        case (.speculative, .unmetered):
            return .warm(PrewarmPlan(maxHosts: speculativeMaxHosts, prohibitsExpensivePaths: true))
        case (.userIntent, .unmetered), (.userIntent, .expensive), (.userIntent, .unknown):
            // Unknown proceeds: a cold launch from Siri asks before the first
            // path update lands, and the connection still refuses Low Data Mode.
            return .warm(PrewarmPlan(maxHosts: intentMaxHosts, prohibitsExpensivePaths: false))
        }
    }
}

/// A connection destination built from a stream URL: host, port defaulted by
/// scheme, and whether it is TLS. Two stations on one origin share a key.
public struct PrewarmTarget: Sendable, Hashable {
    public let host: String
    public let port: UInt16
    public let useTLS: Bool

    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(), host.isEmpty == false else { return nil }
        let useTLS = scheme == "https"
        let resolvedPort = url.port ?? (useTLS ? 443 : 80)
        guard (1 ... 65535).contains(resolvedPort) else { return nil }
        self.host = host
        self.port = UInt16(resolvedPort)
        self.useTLS = useTLS
    }
}
