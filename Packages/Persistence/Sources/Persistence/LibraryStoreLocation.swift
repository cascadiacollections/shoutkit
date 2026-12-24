import Foundation

/// The widget reads snapshots. Only the phone process needs a SQLite store.
/// Resolve its location before opening either the synced or local container.
@MainActor
enum LibraryStoreLocation {
    static func resolve(
        previous: URL,
        privateDefault: URL,
        lockCoordinator: StoreLockCoordinator,
        copy: (URL, URL) throws -> Void,
    ) throws -> URL {
        let files = FileManager.default
        let root = privateDefault.deletingLastPathComponent()
        let directory = root.appendingPathComponent("ShoutKitLibrary", isDirectory: true)
        let destination = directory.appendingPathComponent(privateDefault.lastPathComponent)

        // Once published, the private copy wins even if the old store remains
        // or the App Group entitlement changes.
        if try exists(destination) {
            return destination
        }
        if previous.standardizedFileURL == privateDefault.standardizedFileURL {
            return privateDefault
        }
        guard try exists(previous) else {
            if try exists(privateDefault) {
                return privateDefault
            }
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            return destination
        }

        // Publish the whole directory in one rename on the same volume. A
        // killed or failed copy must never look like a completed upgrade.
        let staged = root.appendingPathComponent(".ShoutKitLibrary-staging", isDirectory: true)
        let copied = try lockCoordinator.performStoreCopy {
            if try exists(staged) {
                try files.removeItem(at: staged)
            }
            try files.createDirectory(at: staged, withIntermediateDirectories: true)
            defer { try? files.removeItem(at: staged) }
            try copy(previous, staged.appendingPathComponent(destination.lastPathComponent))
            if try exists(directory) {
                _ = try files.replaceItemAt(directory, withItemAt: staged)
            } else {
                try files.moveItem(at: staged, to: directory)
            }
        }
        // No time to copy on this launch. Keep using the original and retry
        // at the next launch, without creating a second, empty library.
        return copied ? destination : previous
    }

    /// An inaccessible store (e.g. protected data) is not a fresh install.
    private static func exists(_ url: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch CocoaError.fileReadNoSuchFile {
            return false
        }
    }
}
