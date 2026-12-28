import CoreData
import Foundation

/// Whether the process can be suspended out from under a SQLite lock.
public enum StoreExecutionPhase: Equatable, Sendable {
    /// Foreground. iOS will not suspend the process, so a save needs no assertion.
    case foreground
    /// Inactive or background. A lock has to sit inside one shared background
    /// assertion, and a refusal means the process is already suspending.
    case background
}

enum StoreLockOutcome: Equatable {
    /// `context.save()` ran.
    case performed
    /// The save did not run. The in-memory edits stay put for a later attempt.
    case deferred
}

/// One background assertion shared by every in-flight library lock.
///
/// A task per query is what piled power assertions up until SpringBoard was
/// killed. Callers hold tickets instead. ``invalidate()`` drops every ticket
/// when the system expires the task, so a later `release` cannot end a
/// replacement task early.
@MainActor
private final class CoalescedBackgroundAssertion {
    struct Hold: Equatable {
        fileprivate let generation: Int
        fileprivate let id: Int
    }

    private enum BlockReason {
        case refusedBySystem
        case expired
    }

    private let begin: () -> Bool
    private let end: () -> Void
    private let canRetryAfterExpiration: () -> Bool
    private var generation = 0
    private var nextID = 0
    private var outstanding: Set<Int> = []
    private var blockReason: BlockReason?

    init(
        begin: @escaping () -> Bool,
        end: @escaping () -> Void,
        canRetryAfterExpiration: @escaping () -> Bool,
    ) {
        self.begin = begin
        self.end = end
        self.canRetryAfterExpiration = canRetryAfterExpiration
    }

    func acquire() -> Hold? {
        switch blockReason {
        case .refusedBySystem:
            return nil
        case .expired:
            guard canRetryAfterExpiration() else { return nil }
            blockReason = nil
        case nil:
            break
        }
        if outstanding.isEmpty {
            guard begin() else {
                blockReason = .refusedBySystem
                return nil
            }
        }
        nextID += 1
        outstanding.insert(nextID)
        return Hold(generation: generation, id: nextID)
    }

    func release(_ hold: Hold) {
        guard hold.generation == generation,
              outstanding.remove(hold.id) != nil
        else { return }
        if outstanding.isEmpty {
            end()
        }
    }

    func resetRefusal() {
        blockReason = nil
    }

    func renewIfBudgetAvailable() {
        if blockReason != nil, canRetryAfterExpiration() {
            blockReason = nil
        }
    }

    /// The system already ended the task. Forget every ticket without ending
    /// a second time.
    func invalidate() {
        blockReason = .expired
        generation += 1
        outstanding.removeAll()
    }
}

/// Brackets library saves so a SQLite lock is not taken while the process is
/// suspending, and so iOS is asked to stay awake until that lock is gone.
///
/// Listening-history saves and the stream-URL refresh run while the app is
/// backgrounded. With iCloud sync on, `context.save()` returning is not the
/// end of the lock: CloudKit's export and import keep using the store on
/// another queue, which is the shape of the 0xdead10cc crash (main thread
/// idle, Core Data inside SQLite on a background queue). Fetches are not
/// wrapped. One assertion covers every in-flight save and mirror event.
///
/// Explicitly @MainActor: ``isolated deinit`` removes the mirror observer.
@MainActor
public final class StoreLockCoordinator {
    private let phase: () -> StoreExecutionPhase
    private let scheduleMirrorFollowUp: (@MainActor @escaping () -> Void) -> Void
    private let assertion: CoalescedBackgroundAssertion

    /// Keep the assertion up briefly after a save or mirror event so trailing
    /// Core Data SQLite work stays covered after the notification arrives.
    public var coversMirrorFollowUp = false

    /// Skip background commits outright instead of saving and waking CloudKit
    /// mirroring during a locked-screen session or background wake.
    public var defersBackgroundSaves = false

    private var deferred = false
    private var mirrorIDs: Set<UUID> = []
    private var mirrorHolds: [UUID: CoalescedBackgroundAssertion.Hold] = [:]
    private var followUpArmed = false
    private var followUpHold: CoalescedBackgroundAssertion.Hold?
    private var followUpToken = 0
    private var mirrorObserver: any NSObjectProtocol?
    private var mirrorCenter: NotificationCenter?

    var isBackground: Bool {
        phase() == .background
    }

    public init(
        phase: @escaping @MainActor () -> StoreExecutionPhase,
        beginAssertion: @escaping @MainActor () -> Bool,
        endAssertion: @escaping @MainActor () -> Void,
        canRetryAfterExpiration: @escaping @MainActor () -> Bool = { false },
        scheduleMirrorFollowUp: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { finish in
            finish()
        },
    ) {
        self.phase = phase
        self.scheduleMirrorFollowUp = scheduleMirrorFollowUp
        assertion = CoalescedBackgroundAssertion(
            begin: beginAssertion,
            end: endAssertion,
            canRetryAfterExpiration: canRetryAfterExpiration,
        )
    }

    isolated deinit {
        if let mirrorObserver, let mirrorCenter {
            mirrorCenter.removeObserver(mirrorObserver)
        }
    }

    /// `false` when the body did not run. A throw leaves the assertion released.
    @discardableResult
    func performLocked(_ body: () throws -> Void) rethrows -> StoreLockOutcome {
        let background = phase() == .background
        let saveHold: CoalescedBackgroundAssertion.Hold?
        if background {
            if defersBackgroundSaves {
                deferred = true
                return .deferred
            }
            guard let hold = assertion.acquire() else {
                deferred = true
                return .deferred
            }
            saveHold = hold
        } else {
            saveHold = nil
        }

        do {
            try body()
        } catch {
            if let saveHold {
                assertion.release(saveHold)
            }
            throw error
        }

        deferred = false
        if coversMirrorFollowUp {
            armMirrorFollowUp(whileBackground: background)
        }
        if let saveHold {
            assertion.release(saveHold)
        }
        return .performed
    }

    /// Scene-phase changes. Foreground drops the assertion and reports whether
    /// a save is waiting. Background covers mirror events and a follow-up that
    /// started while the app was still foreground.
    func refreshForCurrentPhase() -> Bool {
        if phase() == .foreground {
            dropBackgroundHolds()
            assertion.resetRefusal()
            return deferred
        }
        refreshBackgroundHolds()
        return false
    }

    /// Called when a new background lease begins (app refresh, Siri intent, or
    /// post-audio pause) so an earlier expiration does not leave active mirror
    /// events unprotected when fresh background execution time is available.
    public func noteBackgroundExecutionRenewed() {
        guard phase() == .background else { return }
        assertion.renewIfBudgetAvailable()
        refreshBackgroundHolds()
    }

    /// Nothing unsaved remains, so a later foreground pass should not flush.
    func clearDeferred() {
        deferred = false
    }

    /// Request time before copying the old shared store, even at foreground
    /// launch. The copy may overlap a transition out of the app.
    func performStoreCopy(_ copy: () throws -> Void) rethrows -> Bool {
        guard let hold = assertion.acquire() else { return false }
        defer { assertion.release(hold) }
        try copy()
        return true
    }

    /// Expiration exhausts this background interval. Reacquiring here would
    /// let a queued export or save run as UIKit suspends us.
    public func invalidateAssertion() {
        assertion.invalidate()
        mirrorHolds.removeAll()
        followUpHold = nil
        followUpArmed = false
        followUpToken += 1
    }

    func noteMirrorEventStarted(_ id: UUID) {
        guard mirrorIDs.insert(id).inserted,
              phase() == .background,
              let hold = assertion.acquire()
        else { return }
        mirrorHolds[id] = hold
    }

    func noteMirrorEventEnded(_ id: UUID) {
        guard mirrorIDs.remove(id) != nil else { return }
        let hold = mirrorHolds.removeValue(forKey: id)
        let background = phase() == .background
        if coversMirrorFollowUp, mirrorIDs.isEmpty, hold != nil || background == false {
            armMirrorFollowUp(whileBackground: background)
        }
        if let hold {
            assertion.release(hold)
        }
    }

    /// CloudKit posts one notification when an import, export, or setup
    /// starts and another when it ends. The store lock lives in that gap.
    public func observeMirrorEvents(in center: NotificationCenter = .default) {
        guard mirrorObserver == nil else { return }
        mirrorCenter = center
        mirrorObserver = center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            // Pull the Sendable fields out before the main-actor hop.
            // `Notification` itself is not safe to send across.
            let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event
            let identifier = event?.identifier
            let stillRunning = event.map { $0.endDate == nil }
            MainActor.assumeIsolated {
                guard let self, let identifier, let stillRunning else { return }
                if stillRunning {
                    self.noteMirrorEventStarted(identifier)
                } else {
                    self.noteMirrorEventEnded(identifier)
                }
            }
        }
    }

    private func armMirrorFollowUp(whileBackground background: Bool) {
        followUpToken += 1
        let token = followUpToken
        followUpArmed = true
        if background, followUpHold == nil {
            followUpHold = assertion.acquire()
        }
        scheduleMirrorFollowUp { [weak self] in
            self?.completeMirrorFollowUp(token)
        }
    }

    private func completeMirrorFollowUp(_ token: Int) {
        guard token == followUpToken else { return }
        followUpArmed = false
        guard let hold = followUpHold else { return }
        followUpHold = nil
        assertion.release(hold)
    }

    private func refreshBackgroundHolds() {
        guard phase() == .background else { return }
        for id in mirrorIDs where mirrorHolds[id] == nil {
            guard let hold = assertion.acquire() else { return }
            mirrorHolds[id] = hold
        }
        guard followUpArmed, followUpHold == nil else { return }
        followUpHold = assertion.acquire()
    }

    private func dropBackgroundHolds() {
        for id in mirrorHolds.keys {
            if let hold = mirrorHolds[id] {
                assertion.release(hold)
            }
        }
        mirrorHolds.removeAll()
        if let hold = followUpHold {
            assertion.release(hold)
            followUpHold = nil
        }
        followUpArmed = false
        // A follow-up scheduled before this returns must not release a task
        // acquired for a later backgrounding.
        followUpToken += 1
    }
}
