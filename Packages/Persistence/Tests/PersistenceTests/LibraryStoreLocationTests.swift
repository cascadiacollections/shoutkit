import Foundation
@testable import Persistence
import Testing

@MainActor
struct LibraryStoreLocationTests {
    private let files = FileManager.default
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var previous: URL {
        root.appendingPathComponent("group/default.store")
    }

    private var local: URL {
        root.appendingPathComponent("private/default.store")
    }

    private func prepareStore() throws {
        try files.createDirectory(at: previous.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: previous)
    }

    private func coordinator(granted: Bool = true) -> StoreLockCoordinator {
        StoreLockCoordinator(phase: { .background }, beginAssertion: { granted }, endAssertion: {})
    }

    @Test func `fresh install stays private and an already private library stays in place`() throws {
        defer { try? files.removeItem(at: root) }
        let fresh = try LibraryStoreLocation.resolve(
            previous: previous, privateDefault: local, lockCoordinator: coordinator(),
        ) { _, _ in Issue.record("no library to copy") }
        #expect(fresh.path.hasPrefix(local.deletingLastPathComponent().path + "/"))
        #expect(!files.fileExists(atPath: previous.path))

        try Data([2]).write(to: local)
        let existing = try LibraryStoreLocation.resolve(
            previous: previous, privateDefault: local, lockCoordinator: coordinator(),
        ) { _, _ in Issue.record("already private") }
        #expect(existing == local)
    }

    @Test func `a refused copy leaves the original authoritative`() throws {
        defer { try? files.removeItem(at: root) }
        try prepareStore()
        let url = try LibraryStoreLocation.resolve(
            previous: previous, privateDefault: local, lockCoordinator: coordinator(granted: false),
        ) { _, _ in Issue.record("copy ran without time") }
        #expect(url == previous)
        #expect(try Data(contentsOf: url) == Data([1]))
    }

    @Test func `failed copy retries and a relaunch never overwrites newer edits`() throws {
        defer { try? files.removeItem(at: root) }
        try prepareStore()
        var held = false
        let lock = StoreLockCoordinator(
            phase: { .foreground },
            beginAssertion: {
                held = true
                return true
            },
            endAssertion: { held = false },
        )
        #expect(throws: CocoaError.self) {
            try LibraryStoreLocation.resolve(
                previous: previous, privateDefault: local, lockCoordinator: lock,
            ) { _, url in
                #expect(held)
                try Data([0]).write(to: url)
                throw CocoaError(.fileWriteOutOfSpace)
            }
        }
        #expect(!held)
        let url = try LibraryStoreLocation.resolve(
            previous: previous, privateDefault: local, lockCoordinator: lock,
        ) { source, staged in
            #expect(held)
            try files.copyItem(at: source, to: staged)
            try Data([3]).write(to: staged.appendingPathExtension("sidecar"))
        }
        #expect(!held)
        #expect(url != previous)
        #expect(try Data(contentsOf: url) == Data([1]))
        #expect(try Data(contentsOf: url.appendingPathExtension("sidecar")) == Data([3]))

        try Data([2]).write(to: url)
        let reopened = try LibraryStoreLocation.resolve(
            previous: previous, privateDefault: local, lockCoordinator: lock,
        ) { _, _ in Issue.record("recopied stale library") }
        #expect(try Data(contentsOf: reopened) == Data([2]))
        #expect(try Data(contentsOf: previous) == Data([1]))
    }

    @Test func `existing empty private directory does not block upgrade copy`() throws {
        defer { try? files.removeItem(at: root) }
        try prepareStore()
        let directory = local.deletingLastPathComponent()
            .appendingPathComponent("ShoutKitLibrary", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = try LibraryStoreLocation.resolve(
            previous: previous, privateDefault: local, lockCoordinator: coordinator(),
        ) { source, staged in
            try files.copyItem(at: source, to: staged)
            try Data([4]).write(to: staged.appendingPathExtension("sidecar"))
        }

        #expect(url == directory.appendingPathComponent(local.lastPathComponent))
        #expect(try Data(contentsOf: url) == Data([1]))
        #expect(try Data(contentsOf: url.appendingPathExtension("sidecar")) == Data([4]))
    }
}
