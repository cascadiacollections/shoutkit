// Imported into every mirrored target by a compiler flag (see Package.swift),
// so the package sources build on Linux without an edit.

// On Linux `URLRequest` and `XMLParser` live outside Foundation proper.

@_exported import Foundation
@_exported import FoundationNetworking
@_exported import FoundationXML

public extension Bundle {
    /// SwiftPM gives a target with resources `Bundle.module`. The mirrored
    /// targets carry no string catalog, so every string falls back to its key.
    static let module = Bundle.main
}

/// Foundation on Linux has no `String.LocalizationValue`. This takes the same
/// literals and interpolations and keeps the English text as written.
public struct LocalizedText: ExpressibleByStringInterpolation {
    let text: String

    public init(stringLiteral value: String) {
        text = value
    }

    public init(stringInterpolation: DefaultStringInterpolation) {
        text = String(stringInterpolation: stringInterpolation)
    }
}

public extension String {
    init(localized value: LocalizedText, bundle _: Bundle, comment _: StaticString? = nil) {
        self = value.text
    }
}

public extension FileManager {
    /// App Groups are an Apple-platform container. There is none here, which
    /// the widget stores already treat as "nothing staged"; the fuzz targets
    /// point them at a directory through their test override instead.
    func containerURL(forSecurityApplicationGroupIdentifier _: String) -> URL? {
        nil
    }
}
