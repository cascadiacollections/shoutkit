import Synchronization

/// `OSAllocatedUnfairLock` over the standard library's `Mutex`.
public final class OSAllocatedUnfairLock<State>: Sendable {
    private let state: Mutex<State>

    public init(initialState: sending State) {
        state = Mutex(initialState)
    }

    public func withLock<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R {
        try state.withLock { try body(&$0) }
    }
}

public extension OSAllocatedUnfairLock where State == Void {
    convenience init() {
        self.init(initialState: ())
    }

    func withLock<R: Sendable>(_ body: @Sendable () throws -> R) rethrows -> R {
        try withLock { _ in try body() }
    }
}
