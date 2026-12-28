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

    @Test func `deferred background writes stay in memory until foreground`() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-lock-defer-\(UUID().uuidString).store")
        defer { removeStore(at: url) }
        let container = ShoutKitModelContainer.makeContainer(url: url)
        let counters = SuspensionCounters()
        let coordinator = makeCoordinator(counters, defersBackgroundSaves: true)
        let store = LibraryStore(context: ModelContext(container), lockCoordinator: coordinator)
        let station = Station(id: "kexp", name: "KEXP", genre: "Eclectic", listenerCount: 10)
        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        let middle = Date(timeIntervalSince1970: 1_700_000_060)
        let later = Date(timeIntervalSince1970: 1_700_000_120)

        store.logRecentlyHeardTrack(station: station, title: "Before", artist: "A", heardAt: earlier)
        counters.phase = .background
        store.logRecent(station)
        store.logRecentlyHeardTrack(station: station, title: "During", artist: "B", heardAt: middle)
        store.logRecentlyHeardTrack(station: station, title: "During", artist: "B", heardAt: later)

        #expect(counters.begins == 0)
        #expect(try titles(in: container) == ["Before"])
        #expect(try titles(in: store.context) == ["During", "Before"])
        #expect(store.mostRecentStation()?.id == station.id)

        counters.phase = .foreground
        store.noteScenePhaseForLock()

        #expect(try titles(in: container) == ["During", "Before"])
        let reader = ModelContext(container)
        reader.autosaveEnabled = false
        let recents = try reader.fetch(FetchDescriptor<RecentStation>())
        #expect(recents.map(\.stationID) == ["kexp"])
        let persistedDuring = try reader.fetch(
            FetchDescriptor<RecentlyHeardTrack>(predicate: #Predicate { $0.title == "During" }),
        )
        #expect(persistedDuring.count == 1)
        #expect(persistedDuring.first?.heardAt == later)
    }

    @Test func `remote changes in the background wait until foreground and keep deferred edits`() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-lock-remote-\(UUID().uuidString).store")
        defer { removeStore(at: url) }
        let container = ShoutKitModelContainer.makeContainer(url: url)
        let counters = SuspensionCounters()
        let coordinator = makeCoordinator(counters, defersBackgroundSaves: true)
        let store = LibraryStore(context: ModelContext(container), lockCoordinator: coordinator)
        let station = Station(id: "kexp", name: "KEXP", genre: "Eclectic", listenerCount: 10)
        let center = NotificationCenter()
        let token = store.observeRemoteChanges(in: center)
        defer { center.removeObserver(token) }

        store.addFavorite(station)
        counters.phase = .background
        store.logRecentlyHeardTrack(station: station, title: "Pending", artist: "A")

        let remote = ModelContext(container)
        remote.autosaveEnabled = false
        remote.insert(FavoriteStation(stationID: "kexp", name: "KEXP", genre: "Eclectic", sortIndex: 0))
        remote.insert(FavoriteStation(stationID: "wfmu", name: "WFMU", genre: "Freeform", sortIndex: 1))
        try remote.save()

        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        #expect(store.hasDeferredRemoteChange)
        #expect(store.favoriteIDs == ["kexp"])
        #expect(try favoriteCount(in: container) == 3)
        #expect(try titles(in: container).isEmpty)

        counters.phase = .foreground
        store.noteScenePhaseForLock()

        #expect(store.hasDeferredRemoteChange == false)
        #expect(store.favoriteIDs == ["kexp", "wfmu"])
        #expect(try favoriteCount(in: container) == 2)
        #expect(try titles(in: container) == ["Pending"])
    }
}

@MainActor
private final class SuspensionCounters {
    var phase = StoreExecutionPhase.foreground
    var grant = true
    var begins = 0
}

@MainActor
private func makeCoordinator(
    _ counters: SuspensionCounters,
    defersBackgroundSaves: Bool = false,
) -> StoreLockCoordinator {
    let coordinator = StoreLockCoordinator(
        phase: { counters.phase },
        beginAssertion: {
            counters.begins += 1
            return counters.grant
        },
        endAssertion: {},
    )
    coordinator.defersBackgroundSaves = defersBackgroundSaves
    return coordinator
}

@MainActor
private func favoriteCount(in container: ModelContainer) throws -> Int {
    let reader = ModelContext(container)
    reader.autosaveEnabled = false
    return try reader.fetchCount(FetchDescriptor<FavoriteStation>())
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
