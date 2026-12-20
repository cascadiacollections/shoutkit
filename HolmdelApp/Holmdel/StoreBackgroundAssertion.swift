import Persistence
import UIKit

/// The phone's end of ``StoreLockCoordinator``.
///
/// `beginBackgroundTask(withName:expirationHandler:)` is what keeps iOS from
/// suspending the process while SwiftData or CloudKit still holds the library
/// store. The coordinator decides when one task is enough; this type only
/// talks to `UIApplication`.
enum StoreBackgroundAssertion {
    /// How long a save keeps the task after it returns, when iCloud mirroring
    /// is on. The export starts on another queue once `save()` has returned,
    /// and its event notification is what extends the task for the real lock.
    /// One second is the gap between those two, not a per-query assertion.
    static let mirrorFollowUp: Duration = .seconds(1)

    @MainActor
    static func makeCoordinator() -> StoreLockCoordinator {
        let tasks = UIKitBackgroundTask()
        let coordinator = StoreLockCoordinator(
            phase: { Self.phase() },
            beginAssertion: { tasks.begin() },
            endAssertion: { tasks.end() },
            scheduleMirrorFollowUp: { finish in
                Task { @MainActor in
                    try? await Task.sleep(for: mirrorFollowUp)
                    finish()
                }
            },
        )
        tasks.onExpire = { [weak coordinator] in
            coordinator?.invalidateAssertion()
        }
        return coordinator
    }

    @MainActor
    private static func phase() -> StoreExecutionPhase {
        switch UIApplication.shared.applicationState {
        case .active:
            .foreground
        case .inactive, .background:
            // Inactive is the transition into suspension, including the one
            // that produced 0xdead10cc. A lock taken here still needs the task.
            .background
        @unknown default:
            .background
        }
    }
}

/// One live `UIBackgroundTaskIdentifier`. A second `begin` while it is live
/// does not create another task.
@MainActor
private final class UIKitBackgroundTask {
    var onExpire: (@MainActor () -> Void)?
    private var taskID: UIBackgroundTaskIdentifier = .invalid
    /// Identifies the `begin` the expiration handler belongs to, so a handler
    /// that ran before `beginBackgroundTask` returned cannot end the next task.
    private var expirationToken: UUID?

    func begin() -> Bool {
        if taskID != .invalid {
            return true
        }
        let token = UUID()
        expirationToken = token
        let id = UIApplication.shared.beginBackgroundTask(withName: "shoutkit.store-lock") { [weak self] in
            // UIKit calls this synchronously on the main actor. A queued Task
            // may never run before suspension.
            self?.finishExpiration(token: token)
        }
        if expirationToken != token || id == .invalid {
            expirationToken = nil
            if id != .invalid {
                UIApplication.shared.endBackgroundTask(id)
            }
            return false
        }
        taskID = id
        return true
    }

    func end() {
        expirationToken = nil
        let id = taskID
        taskID = .invalid
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
    }

    private func finishExpiration(token: UUID) {
        guard expirationToken == token else { return }
        expirationToken = nil
        let id = taskID
        taskID = .invalid
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        onExpire?()
    }
}
