import Foundation
import SwiftData

// Suspension behavior for ``LibraryStore/save(operation:)``. Split out of
// LibraryStore.swift for the 400-line `file_length` limit.

public extension LibraryStore {
    /// Scene phase changed, or launch finished. Turns autosave back off in case
    /// a view reset it, reconciles any remote change that waited in the
    /// background, flushes deferred edits once active, and covers a CloudKit
    /// event that is still holding the store.
    func noteScenePhaseForLock() {
        context.autosaveEnabled = false
        guard let lockCoordinator else { return }
        let shouldFlush = lockCoordinator.refreshForCurrentPhase()
        guard lockCoordinator.isBackground == false else { return }
        if hasDeferredRemoteChange {
            reconcileAfterRemoteChange()
        }
        if shouldFlush || context.hasChanges {
            flushDeferredSave()
        }
    }

    /// A fresh background execution window started (app refresh, Siri intent,
    /// or post-audio pause). Keeps autosave off and lets the coordinator cover
    /// any active mirror event if fresh background time is available.
    func noteBackgroundExecutionRenewed() {
        context.autosaveEnabled = false
        lockCoordinator?.noteBackgroundExecutionRenewed()
    }

    /// Writes edits that ``save(operation:)`` skipped because the process was
    /// already suspending or deferring background commits. No-op when clean.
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
        context.autosaveEnabled = false
        guard let lockCoordinator else {
            try context.save()
            return true
        }
        return try lockCoordinator.performLocked {
            try self.context.save()
        } == .performed
    }
}
