import Foundation
@testable import Persistence
import SwiftData
import Testing

@MainActor
struct ShoutKitModelContainerTests {
    private enum FixtureError: Error {
        case openFailed
    }

    @Test func `a private store upgrade carries the last committed library rows`() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let previous = root.appendingPathComponent("group/default.store")
        try files.createDirectory(at: previous.deletingLastPathComponent(), withIntermediateDirectories: true)
        let source = ShoutKitModelContainer.makeContainer(url: previous)
        try #require(ShoutKitModelContainer.isPersistentStoreAvailable)
        let writer = ModelContext(source)
        writer.insert(FavoriteStation(stationID: "kexp", name: "KEXP", genre: "Eclectic", sortIndex: 3))
        writer.insert(RecentStation(stationID: "kexp", name: "KEXP", genre: "Eclectic", playCount: 7))
        try writer.save()
        writer.insert(RecentlyHeardTrack(stationID: "kexp", stationName: "KEXP", title: "Song", artist: nil))
        try writer.save()

        let destination = try LibraryStoreLocation.resolve(
            previous: previous,
            privateDefault: root.appendingPathComponent("private/default.store"),
            lockCoordinator: StoreLockCoordinator(phase: { .foreground }, beginAssertion: { true }, endAssertion: {}),
            copy: ShoutKitModelContainer.copyStore,
        )
        try #require(destination != previous)
        let upgraded = ShoutKitModelContainer.makeContainer(url: destination)
        try #require(ShoutKitModelContainer.isPersistentStoreAvailable)
        let reader = ModelContext(upgraded)
        #expect(try reader.fetch(FetchDescriptor<FavoriteStation>()).first?.sortIndex == 3)
        #expect(try reader.fetch(FetchDescriptor<RecentStation>()).first?.playCount == 7)
        #expect(try reader.fetch(FetchDescriptor<RecentlyHeardTrack>()).first?.title == "Song")
    }

    @Test func `persistent store success keeps availability true`() {
        var openCalls = 0

        _ = ShoutKitModelContainer.makeContainer(inMemory: true) { configuration in
            openCalls += 1
            return try ModelContainer(for: ShoutKitModelContainer.schema, configurations: [configuration])
        }

        #expect(openCalls == 1)
        #expect(ShoutKitModelContainer.isPersistentStoreAvailable)
    }

    @Test func `persistent store failure retries once before success`() {
        var openCalls = 0

        _ = ShoutKitModelContainer.makeContainer(inMemory: false) { configuration in
            openCalls += 1
            if openCalls == 1 {
                throw FixtureError.openFailed
            }
            return try ModelContainer(for: ShoutKitModelContainer.schema, configurations: [configuration])
        }

        #expect(openCalls == 2)
        #expect(ShoutKitModelContainer.isPersistentStoreAvailable)
    }

    @Test func `persistent store failure falls back to in memory and marks unavailable`() throws {
        var openCalls = 0

        let container = ShoutKitModelContainer.makeContainer(inMemory: false) { _ in
            openCalls += 1
            throw FixtureError.openFailed
        }

        #expect(openCalls == 2)
        #expect(ShoutKitModelContainer.isPersistentStoreAvailable == false)

        let context = ModelContext(container)
        context.insert(FavoriteStation(stationID: "fallback", name: "Fallback", genre: "Test"))
        try context.save()
    }
}
