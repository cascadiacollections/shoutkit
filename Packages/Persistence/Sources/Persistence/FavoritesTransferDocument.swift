import Foundation
import RadioDirectory

public struct FavoritesTransferDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var favorites: [Favorite]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        favorites: [Favorite],
    ) {
        self.schemaVersion = schemaVersion
        self.favorites = favorites
    }
}

public extension FavoritesTransferDocument {
    struct Favorite: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var streamURL: String?
        public var genre: String
        public var artworkURL: String?
        public var sortIndex: Int

        public init(
            id: String,
            name: String,
            streamURL: String?,
            genre: String,
            artworkURL: String?,
            sortIndex: Int,
        ) {
            self.id = id
            self.name = name
            self.streamURL = streamURL
            self.genre = genre
            self.artworkURL = artworkURL
            self.sortIndex = sortIndex
        }
    }
}

public struct FavoritesImportResult: Equatable, Sendable {
    public let addedCount: Int
    public let skippedExistingCount: Int

    public init(addedCount: Int, skippedExistingCount: Int) {
        self.addedCount = addedCount
        self.skippedExistingCount = skippedExistingCount
    }
}

public enum FavoritesTransferError: Error, Equatable, LocalizedError {
    case unsupportedSchemaVersion(Int)
    case saveFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedSchemaVersion(version):
            "Unsupported favorites backup format version: \(version)."
        case let .saveFailed(message):
            message
        }
    }
}

public extension FavoritesTransferDocument {
    /// How an export is written: stable keys, so two backups of the same
    /// favorites are the same file.
    static func encoded(_ document: Self) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    /// Reads a backup file and returns the favorites an import may add, in
    /// the order it adds them.
    ///
    /// A backup is a file the listener picked, and it may have come from
    /// anywhere, so it gets the rules the app's other doors apply
    /// (``CustomStation/streamURL(from:)``, `StationLink`, the directory
    /// mappings) before anything reaches the library and syncs to every
    /// device: a stream URL is http or https with a host, artwork is https,
    /// a favorite has an ID and a name. A favorite whose stream URL breaks
    /// that is left out, since it could not play; bad artwork is dropped and
    /// the favorite kept. The first of two favorites with one ID wins, in
    /// `sortIndex` order and then file order.
    static func importableFavorites(from data: Data) throws -> [Favorite] {
        let document = try JSONDecoder().decode(Self.self, from: data)
        guard document.schemaVersion == currentSchemaVersion else {
            throw FavoritesTransferError.unsupportedSchemaVersion(document.schemaVersion)
        }
        var seenIDs = Set<String>()
        return document.favorites
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.sortIndex == rhs.element.sortIndex {
                    return lhs.offset < rhs.offset
                }
                return lhs.element.sortIndex < rhs.element.sortIndex
            }
            .compactMap { _, favorite in
                guard let importable = favorite.importable, seenIDs.insert(importable.id).inserted else { return nil }
                return importable
            }
    }
}

extension FavoritesTransferDocument.Favorite {
    /// This favorite as an import stores it, or `nil` when it can't be.
    var importable: Self? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false, name.isEmpty == false else {
            return nil
        }
        let stream = streamURL.flatMap(Self.present)
        if let stream, Self.isWebURL(stream, allowing: ["http", "https"]) == false {
            return nil
        }
        let artwork = artworkURL.flatMap(Self.present).flatMap { Self.isWebURL($0, allowing: ["https"]) ? $0 : nil }
        var copy = self
        copy.name = name
        copy.streamURL = stream
        copy.artworkURL = artwork
        return copy
    }

    /// `text`, unless it is blank: an empty field means no URL.
    private static func present(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    /// Whether `text` reads as a URL with one of `schemes` and a host.
    ///
    /// `URLComponents` must read it too: that is how the add-station field
    /// reads an address, and some text `URL` takes it refuses (`http://1.` and
    /// a U+FEFF, found by the `url-rules` fuzz target).
    private static func isWebURL(_ text: String, allowing schemes: Set<String>) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              URLComponents(string: text) != nil
        else {
            return false
        }
        return schemes.contains(scheme) && StreamPlaylists.hasHost(url)
    }
}
