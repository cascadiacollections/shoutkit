import Foundation
import Observation
@testable import Playback
import RadioDirectory
import Synchronization
import Testing

/// ``PlaybackController/phase(for:)`` is what a station row binds to, and a
/// row is only redrawn when something it read changes.
///
/// It returned `.idle` at a guard on `activeStation`, which is not observed,
/// before it read `state`, which is. A row for any station but the active one
/// had therefore read nothing, and was not told when its own station started.
/// Lists that redraw for another reason hid this: Favorites' rows come from a
/// query that changes when a station is played. Search's do not, so a result
/// that was tapped played and went on being drawn as idle.
@MainActor
struct PlaybackPhaseObservationTests {
    @Test func `a row for an idle station is told when that station starts`() {
        let controller = makeController(stations: [station()], output: FakeAudioOutput())
        let changed = ChangeFlag()

        let phase = withObservationTracking {
            controller.phase(for: station())
        } onChange: {
            changed.set()
        }
        #expect(phase == .idle)

        controller.play(station())

        #expect(changed.isSet)
        #expect(controller.phase(for: station()) == .loading)
    }

    @Test func `a row for another station is told when the station changes`() {
        let controller = makeController(stations: [station(), station("kcrw")], output: FakeAudioOutput())
        controller.play(station())
        let changed = ChangeFlag()

        let phase = withObservationTracking {
            controller.phase(for: station("kcrw"))
        } onChange: {
            changed.set()
        }
        #expect(phase == .idle)

        controller.play(station("kcrw"))

        #expect(changed.isSet)
    }
}

/// `onChange` is `@Sendable` and may be called from anywhere, so the flag it
/// sets is locked rather than captured as a `var`.
private final class ChangeFlag: Sendable {
    private let storage = Mutex(false)

    var isSet: Bool {
        storage.withLock { $0 }
    }

    func set() {
        storage.withLock { $0 = true }
    }
}
