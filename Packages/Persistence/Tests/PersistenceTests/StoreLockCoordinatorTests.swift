import Foundation
@testable import Persistence
import Testing

@MainActor
private final class LockCounters {
    var phase = StoreExecutionPhase.foreground
    var grant = true
    var begins = 0
    var ends = 0
    var finishes: [() -> Void] = []
}

@MainActor
private func makeCoordinator(
    _ counters: LockCounters,
    coversFollowUp: Bool = false,
) -> StoreLockCoordinator {
    let coordinator = StoreLockCoordinator(
        phase: { counters.phase },
        beginAssertion: {
            counters.begins += 1
            return counters.grant
        },
        endAssertion: { counters.ends += 1 },
        scheduleMirrorFollowUp: { finish in
            counters.finishes.append(finish)
        },
    )
    coordinator.coversMirrorFollowUp = coversFollowUp
    return coordinator
}

@MainActor
struct StoreLockCoordinatorTests {
    @Test func `a foreground save takes no assertion`() {
        let counters = LockCounters()
        let coordinator = makeCoordinator(counters)

        #expect(coordinator.performLocked {} == .performed)
        #expect(counters.begins == 0)
        #expect(counters.ends == 0)
    }

    @Test func `a background save holds one assertion across the work`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters)
        var heldDuringWork = false

        #expect(coordinator.performLocked {
            heldDuringWork = counters.begins == 1 && counters.ends == 0
        } == .performed)

        #expect(heldDuringWork)
        #expect(counters.ends == 1)
    }

    @Test func `nested background saves share one assertion`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters)

        coordinator.performLocked {
            #expect(coordinator.performLocked {} == .performed)
        }

        #expect(counters.begins == 1)
        #expect(counters.ends == 1)
    }

    @Test func `a refused assertion skips the save and the next one`() {
        let counters = LockCounters()
        counters.phase = .background
        counters.grant = false
        let coordinator = makeCoordinator(counters)
        var ran = false

        #expect(coordinator.performLocked { ran = true } == .deferred)
        #expect(coordinator.performLocked { ran = true } == .deferred)

        #expect(ran == false)
        #expect(counters.begins == 1)
        #expect(counters.ends == 0)
        #expect(coordinator.refreshForCurrentPhase() == false)
    }

    @Test func `returning to the foreground allows the deferred save`() {
        let counters = LockCounters()
        counters.phase = .background
        counters.grant = false
        let coordinator = makeCoordinator(counters)
        _ = coordinator.performLocked {}

        counters.phase = .foreground
        #expect(coordinator.refreshForCurrentPhase())

        counters.phase = .background
        counters.grant = true
        var ran = false
        #expect(coordinator.performLocked { ran = true } == .performed)
        #expect(ran)
        #expect(counters.begins == 2)
        #expect(counters.ends == 1)
    }

    @Test func `a thrown save still ends the assertion`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters)

        #expect(throws: LockTestError.self) {
            try coordinator.performLocked { throw LockTestError() }
        }
        #expect(counters.begins == 1)
        #expect(counters.ends == 1)
    }

    @Test func `an expired assertion does not end the task a second time`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters)

        coordinator.performLocked {
            coordinator.invalidateAssertion()
        }

        #expect(counters.begins == 1)
        #expect(counters.ends == 0)
    }

    @Test func `expiration blocks saves and mirror renewals until foreground`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters, coversFollowUp: true)
        let id = UUID()
        coordinator.performLocked {}
        coordinator.noteMirrorEventStarted(id)
        let staleFinish = counters.finishes[0]

        coordinator.invalidateAssertion()
        #expect(coordinator.refreshForCurrentPhase() == false)
        #expect(coordinator.performLocked { Issue.record("save after expiration") } == .deferred)
        #expect(counters.begins == 1)

        counters.phase = .foreground
        #expect(coordinator.refreshForCurrentPhase())
        counters.phase = .background
        #expect(coordinator.performLocked {} == .performed)
        coordinator.noteMirrorEventEnded(id)
        staleFinish()
        #expect(counters.begins == 2)
        #expect(counters.ends == 0)
        counters.finishes.last?()
        #expect(counters.ends == 1)
    }

    @Test func `a mirror event in the background holds the assertion until it ends`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters)
        let id = UUID()

        coordinator.noteMirrorEventStarted(id)
        coordinator.noteMirrorEventStarted(id)
        #expect(counters.begins == 1)
        #expect(counters.ends == 0)

        coordinator.noteMirrorEventEnded(id)
        coordinator.noteMirrorEventEnded(id)
        #expect(counters.ends == 1)
    }

    @Test func `backgrounding during a mirror event starts the assertion`() {
        let counters = LockCounters()
        let coordinator = makeCoordinator(counters)
        let id = UUID()

        coordinator.noteMirrorEventStarted(id)
        #expect(counters.begins == 0)

        counters.phase = .background
        #expect(coordinator.refreshForCurrentPhase() == false)
        #expect(counters.begins == 1)

        coordinator.noteMirrorEventEnded(id)
        #expect(counters.ends == 1)
    }

    @Test func `a mirror follow-up keeps the assertion until it is finished`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters, coversFollowUp: true)

        #expect(coordinator.performLocked {} == .performed)
        #expect(counters.begins == 1)
        #expect(counters.ends == 0)
        #expect(counters.finishes.count == 1)

        counters.finishes[0]()
        #expect(counters.ends == 1)
    }

    @Test func `the follow-up outlives the save and the mirror event outlives the follow-up`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters, coversFollowUp: true)
        let id = UUID()

        coordinator.performLocked {}
        coordinator.noteMirrorEventStarted(id)
        counters.finishes[0]()
        #expect(counters.begins == 1)
        #expect(counters.ends == 0)

        coordinator.noteMirrorEventEnded(id)
        #expect(counters.ends == 1)
    }

    @Test func `foregrounding drops a follow-up before its callback can end a later task`() {
        let counters = LockCounters()
        counters.phase = .background
        let coordinator = makeCoordinator(counters, coversFollowUp: true)
        coordinator.performLocked {}
        let finish = counters.finishes[0]

        counters.phase = .foreground
        #expect(coordinator.refreshForCurrentPhase() == false)
        #expect(counters.ends == 1)

        finish()
        #expect(counters.ends == 1)
    }
}

private struct LockTestError: Error, Equatable {}
