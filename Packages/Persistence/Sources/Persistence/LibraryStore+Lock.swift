import Foundation
import SwiftData

// Suspension behavior for ``LibraryStore/save(operation:)``. Split out of
// LibraryStore.swift for the 400-line `file_length` limit.

public extension LibraryStore {
    /// Scene phase changed, or launch finished. Turns autosave back off in case
    /// a view reset it, flushes a save that had to wait, and covers a CloudKit
    /// event that is still holding the store.
    func noteScenePhaseForLock() {
        context.autosaveEnabled = false
        guard let lockCoordinator, lockCoordinator.refreshForCurrentPhase() else { return }
        flushDeferredSave()
    }

    /// Writes edits that ``save(operation:)`` skipped because the process was
    /// already suspending. No-op when the context is clean.
    func flushDeferredSave() {
        guard context.hasChanges else {
            lockCoordinator?.clearDeferred()
            return
        }
        save(operation: "flush deferred library save")
    }

    /// `false` when the coordinator skipped the lock. Throws only if `save()` did.
    /// `internal` stays explicit: a `public extension` would otherwise publish it.
    internal func commit() throws -> Bool {
        guard let lockCoordinator else {
            try context.save()
            return true
        }
        return try lockCoordinator.performLocked {
            try self.context.save()
        } == .performed
    }
}
