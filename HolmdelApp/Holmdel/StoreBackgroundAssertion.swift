import Foundation
import Observation
import Persistence
import Playback
import UIKit

/// The phone's end of ``StoreLockCoordinator``.
///
/// `beginBackgroundTask(withName:expirationHandler:)` is what keeps iOS from
/// suspending the process while SwiftData or CloudKit still holds the library
/// store. The coordinator decides when one task is enough; this type only
/// talks to `UIApplication`.
enum StoreBackgroundAssertion {
    /// How long a save or mirror event keeps the task after it returns, when
    /// iCloud mirroring is on. One second covers the gap between `save()` or
    /// `endDate != nil` and trailing Core Data SQLite work on another queue.
    static let mirrorFollowUp: Duration = .seconds(1)
    /// Minimum remaining background execution time required before starting a
    /// fresh assertion after an earlier task expired or was refused.
    private static let minimumFreshBackgroundTime: TimeInterval = 10

    @MainActor
    static func makeCoordinator() -> StoreLockCoordinator {
        let tasks = UIKitBackgroundTask()
        let coordinator = StoreLockCoordinator(
            phase: { Self.phase() },
            beginAssertion: { tasks.begin() },
            endAssertion: { tasks.end() },
            canRetryAfterExpiration: {
                UIApplication.shared.backgroundTimeRemaining > Self.minimumFreshBackgroundTime
            },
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
    static func observeLifecycle(
        store: LibraryStore,
        playbackController: PlaybackController,
    ) -> StoreLifecycleObserver {
        StoreLifecycleObserver(store: store, playbackController: playbackController)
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

/// Bridges UIKit lifecycle notifications and audio-session stop transitions to
/// ``LibraryStore`` so suspension locks are updated even before SwiftUI
/// delivers `scenePhase` or when playback pauses from the lock screen.
@MainActor
final class StoreLifecycleObserver {
    private let notificationCenter: NotificationCenter
    private var notificationObservers: [any NSObjectProtocol] = []
    private var playbackTask: Task<Void, Never>?

    init(
        store: LibraryStore,
        playbackController: PlaybackController,
        center: NotificationCenter = .default,
    ) {
        notificationCenter = center
        let names: [Notification.Name] = [
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
            UIApplication.didBecomeActiveNotification,
        ]
        notificationObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak store] _ in
                MainActor.assumeIsolated {
                    store?.noteScenePhaseForLock()
                }
            }
        }
        playbackTask = Task { @MainActor [weak store, weak playbackController] in
            var wasStreaming = playbackController?.state.handoffStation != nil
            let streamStates = Observations { [weak playbackController] in
                playbackController.map { $0.state.handoffStation != nil }
            }
            for await isStreaming in streamStates {
                guard Task.isCancelled == false, let store, let isStreaming else { return }
                if wasStreaming, isStreaming == false {
                    store.noteBackgroundExecutionRenewed()
                }
                wasStreaming = isStreaming
            }
        }
    }

    isolated deinit {
        for observer in notificationObservers {
            notificationCenter.removeObserver(observer)
        }
        playbackTask?.cancel()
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
