#if canImport(Network)
    import Foundation
    import Network
    import Synchronization

    /// The live ``NetworkPathProviding``: one `NWPathMonitor` for the process,
    /// started on first use, keeping the latest path. A monitor is cheap (the
    /// system already tracks the path) and reading a cached value keeps the
    /// warm-up decision and the time-to-first-audio label synchronous.
    ///
    /// Before the first update arrives `currentPath` is `nil`, which
    /// ``PrewarmPolicy`` reads as "unknown": speculative warm-ups wait, an
    /// intent warm-up goes ahead with Low Data Mode refused on the connection.
    ///
    /// `@unchecked` because `NWPathMonitor` is not declared `Sendable`; it is
    /// only touched in `init`, and the snapshot is behind the mutex.
    public final class SystemNetworkPathMonitor: NetworkPathProviding, @unchecked Sendable {
        public static let shared = SystemNetworkPathMonitor()

        private let monitor = NWPathMonitor()
        private let latest = Mutex<NetworkPathSnapshot?>(nil)

        private init() {
            monitor.pathUpdateHandler = { [weak self] path in
                let snapshot = NetworkPathSnapshot(
                    isSatisfied: path.status == .satisfied,
                    isExpensive: path.isExpensive,
                    isConstrained: path.isConstrained,
                )
                self?.latest.withLock { $0 = snapshot }
            }
            monitor.start(queue: DispatchQueue(label: "com.cascadiacollections.holmdel.network-path"))
        }

        public var currentPath: NetworkPathSnapshot? {
            latest.withLock { $0 }
        }
    }
#endif
