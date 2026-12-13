// Stand-in for Apple's `os` module, so the package sources that log or take a
// lock build unchanged on Linux. Nothing here records anything: a fuzz run
// logs millions of times, and the fuzzer reports failures itself.

public struct OSLogPrivacy: Sendable {
    public static let `public` = OSLogPrivacy()
    public static let `private` = OSLogPrivacy()
    public static let auto = OSLogPrivacy()
}

public struct OSLogInterpolation: StringInterpolationProtocol {
    public init(literalCapacity _: Int, interpolationCount _: Int) {}

    public mutating func appendLiteral(_: String) {}

    // The value is an autoclosure, as in the real module, and is never
    // evaluated: os_log does not build a message nobody reads either.
    public mutating func appendInterpolation(_: @autoclosure () -> some Any, privacy _: OSLogPrivacy = .auto) {}
}

public struct OSLogMessage: ExpressibleByStringInterpolation {
    public init(stringInterpolation _: OSLogInterpolation) {}
    public init(stringLiteral _: String) {}
}

public struct Logger: Sendable {
    public init(subsystem _: String, category _: String) {}

    public func debug(_: OSLogMessage) {}
    public func info(_: OSLogMessage) {}
    public func notice(_: OSLogMessage) {}
    public func warning(_: OSLogMessage) {}
    public func error(_: OSLogMessage) {}
    public func fault(_: OSLogMessage) {}
}
