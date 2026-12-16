import Foundation
@testable import Persistence
import RadioDirectory
import SwiftData
import Testing

/// The listening-history save is the write that can still be in flight when
/// the phone suspends. These tests use a file-backed store so a second context
/// reads what actually reached disk: the writing context also sees unsaved rows.
@MainActor
struct LibraryStoreSuspensionTests {
    @Test func `the library context does not autosave`() {
        let container = ShoutKitModelContainer.makeContainer(inMemory: true)
        let context = ModelContext(container)

        _ = LibraryStore(context: context)

        #expect(context.autosaveEnabled == false)
    }

    @Test func `a background save that is allowed still reaches disk`() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-lock-ok-\(UUID().uuidString).store")
        defer { removeStore(at: url) }
        let container = ShoutKitModelContainer.makeContainer(url: url)
        let counters = SuspensionCounters()
        counters.phase = .background
        let store = LibraryStore(context: ModelContext(container), lockCoordinator: makeCoordinator(counters))
        let station = Station(id: "kexp", name: "KEXP", genre: "Eclectic", listenerCount: 10)

        store.logRecentlyHeardTrack(station: station, title: "Heard", artist: "A")

        #expect(try titles(in: container) == ["Heard"])
    }

    @Test func `a save while suspending waits and the row already on disk stays`() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-lock-\(UUID().uuidString).store")
        defer { removeStore(at: url) }
        let container = ShoutKitModelContainer.makeContainer(url: url)
        let counters = SuspensionCounters()
        let store = LibraryStore(context: ModelContext(container), lockCoordinator: makeCoordinator(counters))
        let station = Station(id: "kexp", name: "KEXP", genre: "Eclectic", listenerCount: 10)
        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        let later = Date(timeIntervalSince1970: 1_700_000_100)

        store.logRecentlyHeardTrack(station: station, title: "Kept", artist: "A", heardAt: earlier)
        counters.phase = .background
        counters.grant = false
        store.logRecentlyHeardTrack(station: station, title: "Waiting", artist: "B", heardAt: later)

        #expect(store.lastErrorMessage == nil)
        #expect(try titles(in: container) == ["Kept"])
        #expect(try titles(in: store.context) == ["Waiting", "Kept"])

        counters.phase = .foreground
        store.noteScenePhaseForLock()

        #expect(try titles(in: container) == ["Waiting", "Kept"])
    }
}

@MainActor
private final class SuspensionCounters {
    var phase = StoreExecutionPhase.foreground
    var grant = true
}

@MainActor
private func makeCoordinator(_ counters: SuspensionCounters) -> StoreLockCoordinator {
    StoreLockCoordinator(
        phase: { counters.phase },
        beginAssertion: { counters.grant },
        endAssertion: {},
    )
}

@MainActor
private func titles(in container: ModelContainer) throws -> [String] {
    let reader = ModelContext(container)
    reader.autosaveEnabled = false
    let rows = try reader.fetch(
        FetchDescriptor<RecentlyHeardTrack>(
            sortBy: [SortDescriptor(\.heardAt, order: .reverse)],
        ),
    )
    return rows.map { $0.title ?? "" }
}

@MainActor
private func titles(in context: ModelContext) throws -> [String] {
    let rows = try context.fetch(
        FetchDescriptor<RecentlyHeardTrack>(
            sortBy: [SortDescriptor(\.heardAt, order: .reverse)],
        ),
    )
    return rows.map { $0.title ?? "" }
}

private func removeStore(at url: URL) {
    let fileManager = FileManager.default
    try? fileManager.removeItem(at: url)
    try? fileManager.removeItem(at: URL(fileURLWithPath: url.path + "-wal"))
    try? fileManager.removeItem(at: URL(fileURLWithPath: url.path + "-shm"))
}
