public struct OSSignpostID: Sendable {
    public static let exclusive = OSSignpostID()
}

public final class OSSignpostIntervalState: Sendable {}

public struct OSSignposter: Sendable {
    public init(subsystem _: String, category _: String) {}
    public init(logger _: Logger) {}

    public func makeSignpostID() -> OSSignpostID {
        OSSignpostID()
    }

    public func beginInterval(_: StaticString, id _: OSSignpostID = .exclusive) -> OSSignpostIntervalState {
        OSSignpostIntervalState()
    }

    public func beginInterval(
        _: StaticString,
        id _: OSSignpostID = .exclusive,
        _: OSLogMessage,
    ) -> OSSignpostIntervalState {
        OSSignpostIntervalState()
    }

    public func endInterval(_: StaticString, _: OSSignpostIntervalState) {}
    public func endInterval(_: StaticString, _: OSSignpostIntervalState, _: OSLogMessage) {}

    public func emitEvent(_: StaticString, id _: OSSignpostID = .exclusive) {}
    public func emitEvent(_: StaticString, id _: OSSignpostID = .exclusive, _: OSLogMessage) {}
}
