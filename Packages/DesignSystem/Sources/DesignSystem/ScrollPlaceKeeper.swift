import SwiftUI

public extension View {
    /// Keeps a scroll view on the item at its top edge when the scroll view
    /// changes width.
    ///
    /// An adaptive grid has a different number of columns at every width, so
    /// the same scroll offset is a different station after a resize. Folding
    /// an iPhone Duo takes Listen Now's poster grid from seven columns to
    /// three: the row that was at the top unfolded was two rows further down
    /// the outer screen, and further off the deeper the listener had scrolled.
    /// The same holds for a rotation and for a resized iPad window.
    ///
    /// The item at the top is noted as the listener scrolls, and put back
    /// there once a change of width has settled. Apply this to the scroll
    /// view, and ``scrollPlaceTargets()`` to the lazy container inside it
    /// whose items carry an `ID`.
    ///
    /// Only once that container has reached the top edge, though. Above it
    /// there is usually something that is not an item: Listen Now's Recently
    /// Played shelf, Search's filter control. SwiftUI calls the first item the
    /// top one for as long as nothing else is, so putting it back there would
    /// scroll everything above it away on a fold, from the very top of the
    /// screen. Until the items reach the top the offset is the right thing to
    /// keep, and it is what a scroll view keeps on its own.
    ///
    /// And never past the end: where the item at the top would leave the
    /// content ending above the bottom of the scroll view, it rests at its
    /// end instead.
    func keepsScrollPlace(by id: (some Hashable & Sendable).Type) -> some View {
        keepsScrollPlace(by: id, startingOverOn: false)
    }

    /// As ``keepsScrollPlace(by:)``, for a scroll view whose whole content is
    /// replaced: a change of `contents` forgets the place and goes to the top.
    ///
    /// Usually a scroll view gets there by itself, because new content is
    /// shorter than the offset and the offset is clamped. A lazy stack that
    /// has been through a change of width can go on reporting its old height,
    /// and the new content is then above the top edge with nothing drawn.
    func keepsScrollPlace<ID: Hashable & Sendable>(
        by _: ID.Type,
        startingOverOn contents: some Equatable,
    ) -> some View {
        modifier(ScrollPlaceKeeper<ID, _>(contents: contents))
    }

    /// Marks a lazy container's items as the ones ``keepsScrollPlace(by:)``
    /// follows, and tells it when they have reached the scroll view's top.
    ///
    /// One container at a time: each says where it is, and two would
    /// overwrite each other. `isEnabled` is for a view drawn in more than one
    /// place on a screen, only one of which is the list to keep a place in.
    func scrollPlaceTargets(isEnabled: Bool = true) -> some View {
        modifier(ScrollPlaceTargets(isEnabled: isEnabled))
    }
}

/// Whether the items have scrolled up to the top of the scroll view. A
/// reference in the environment, so reporting it does not re-evaluate the
/// container that reports. The keeper does observe it: that is what makes
/// its `onChange` fire.
@Observable
private final class ScrollPlaceHeader {
    var isPassed = false
}

/// What the keeper knows about the scroll view between layout passes.
///
/// A plain class whose fields are not observed: they are written from scroll
/// and geometry callbacks as the listener scrolls, and none of that should
/// re-evaluate the view. The keeper holds it in `@State` for its lifetime
/// only.
private final class ScrollPlace<ID: Hashable & Sendable> {
    /// The item last reported at the top while the scroll view's width was
    /// settled, or `nil` above the items.
    var item: ID?
    var width: CGFloat?
    var isResizing = false
    var isAtRest = true
    var isPastEnd = false
    /// The wait for the width to settle. Each change of width starts it
    /// again. It ends by itself within a second, so it is not cancelled when
    /// the view goes away.
    var settling: Task<Void, Never>?
    /// The wait for a reading past the end to hold. As short-lived.
    var returning: Task<Void, Never>?
    /// The wait to let go of the top after starting over, and `nil` once it
    /// has. Until then the position is its alone. As short-lived.
    var startingOver: Task<Void, Never>?
}

private struct ScrollPlaceKeeper<ID: Hashable & Sendable, Contents: Equatable>: ViewModifier {
    /// What the scroll view is showing, for telling when it is replaced.
    let contents: Contents

    /// Names nothing except for the moment an item is being put back or the
    /// content is replaced, so the scroll view is otherwise the one it would
    /// be without this modifier.
    @State private var position = ScrollPosition(idType: ID.self)
    @State private var header = ScrollPlaceHeader()
    @State private var place = ScrollPlace<ID>()

    func body(content: Content) -> some View {
        content
            .scrollPosition(reportedPosition, anchor: .top)
            .environment(header)
            // Back above the items, the first one is still the last thing
            // SwiftUI reported, and it reports nothing more until another
            // takes its place.
            .onChange(of: header.isPassed) { _, isPassed in
                if isPassed == false, place.isResizing == false {
                    place.item = nil
                }
            }
            .onChange(of: contents) {
                startOver()
            }
            .onScrollPhaseChange { _, phase in
                place.isAtRest = phase == .idle
            }
            // The view's own width, and not the container size in the scroll
            // geometry: that was not reported for every change. Unfolding, it
            // gave 466 pt and 382 pt and never the 867 pt it came to rest at,
            // and folding back it gave nothing, so nothing was put back.
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width.rounded()
            } action: { width in
                guard width > 0, width != place.width else { return }
                let isFirst = place.width == nil
                place.width = width
                guard isFirst == false else { return }
                place.isResizing = true
                place.settling?.cancel()
                place.settling = Task { await settle() }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.isPastEnd
            } action: { _, isPastEnd in
                place.isPastEnd = isPastEnd
                place.returning?.cancel()
                place.returning = isPastEnd ? Task { await returnToEndIfLeftPastIt() } : nil
            }
    }

    /// Where SwiftUI says the scroll view is. The item is noted and the
    /// position is not kept, because a scroll view left bound to an item
    /// keeps to it, and that went wrong three ways. Unfolded near the end of
    /// a list, the item at the top left the list ending above its resting
    /// place. In a lazy grid the item could not be found again halfway
    /// through a posture change, and the results went to their top. And
    /// correcting either from inside the layout pass that reported it hung
    /// the app: the correction was reported back, and corrected again.
    private var reportedPosition: Binding<ScrollPosition> {
        Binding(
            get: { position },
            set: { reported in
                // What is reported during a size change is where the change
                // threw the scroll view, not where the listener was.
                guard place.isResizing == false else { return }
                guard header.isPassed else { return place.item = nil }
                if let item = reported.viewID(type: ID.self) {
                    place.item = item
                }
            },
        )
    }

    /// Goes to the top for new content, and lets go of it again.
    ///
    /// The waits that end in a scroll are for the content that has gone. A
    /// `settle()` still waiting is left to finish, because it is what ends
    /// `isResizing`; with no item to put back, that is all it does.
    private func startOver() {
        place.item = nil
        place.returning?.cancel()
        place.startingOver?.cancel()
        position.scrollTo(edge: .top)
        place.startingOver = Task {
            await land()
            guard Task.isCancelled == false else { return }
            place.startingOver = nil
            letGo()
        }
    }

    /// Names nothing again, unless the content has been replaced meanwhile:
    /// a wait that began before that must not drop the scroll to the top.
    private func letGo() {
        guard place.startingOver == nil else { return }
        position = ScrollPosition(idType: ID.self)
    }

    /// Puts the remembered item back at the top once the width has stopped
    /// changing, and lets go of it again.
    ///
    /// Afterwards, because the middle of a posture change cannot be trusted.
    /// A lazy grid's height is an estimate for a moment: unfolding in the
    /// middle of Search's results it read 655 pt for 2,644 pt of content, and
    /// the offset was clamped to fit.
    private func settle() async {
        try? await Task.sleep(for: scrollPlaceSettleTime)
        guard Task.isCancelled == false else { return }
        if let item = place.item, place.isAtRest {
            position.scrollTo(id: item, anchor: .top)
            await land()
            // An item is put at the top even when the content then ends
            // above the bottom of the scroll view, which is not somewhere a
            // scroll view rests: unfolded from the end of Listen Now, seven
            // columns need far less height than three did.
            if place.isPastEnd, place.isAtRest, place.startingOver == nil, Task.isCancelled == false {
                position.scrollTo(edge: .bottom)
                await land()
            }
            letGo()
        }
        // A width change that arrived meanwhile has its own wait to finish.
        guard Task.isCancelled == false else { return }
        place.isResizing = false
    }

    /// Brings a scroll view that has come to rest beyond its content back to
    /// the end of it.
    ///
    /// Putting an item back can land there a moment after `settle()` has
    /// looked: unfolded at the end of Search's results, the offset moved
    /// 108 pt past the end after `settle()` had found it in bounds.
    /// Only a reading that has held is acted on, and only at rest, so a
    /// lazy stack's passing estimate and a bounce at the end are left alone.
    private func returnToEndIfLeftPastIt() async {
        try? await Task.sleep(for: scrollPlaceSettleTime)
        guard Task.isCancelled == false, place.isResizing == false, place.isAtRest else { return }
        position.scrollTo(edge: .bottom)
        await land()
        // Let go of the end: held, it is where the next content opens. A
        // new search opened at the end of its results, with none drawn.
        letGo()
    }

    /// A beat for a scroll to happen before asking where it went.
    private func land() async {
        try? await Task.sleep(for: scrollPlaceSettleTime / 2)
    }
}

/// How long a scroll view's width has to have held before the place is put
/// back. Longer than a posture change takes to lay out, short enough to read
/// as part of it.
private let scrollPlaceSettleTime: Duration = .milliseconds(300)

private extension ScrollGeometry {
    /// Scrolled beyond the last of the content, which rests with its end at
    /// the bottom inset. Content shorter than the scroll view has no end to
    /// pass: it rests at the top, which is not past anything.
    var isPastEnd: Bool {
        let isBelowTop = contentOffset.y > -contentInsets.top + 1
        let endsShort = visibleRect.maxY > contentSize.height + contentInsets.bottom + 1
        return isBelowTop && endsShort
    }
}

private struct ScrollPlaceTargets: ViewModifier {
    let isEnabled: Bool

    @Environment(ScrollPlaceHeader.self) private var header: ScrollPlaceHeader?
    /// What this container last measured. It is the container's own, so a
    /// new one starts from "not at the top" whatever the last one left.
    @State private var reachesTop = false

    func body(content: Content) -> some View {
        content
            .scrollTargetLayout(isEnabled: isEnabled)
            // The scroll view's own edge, which is above the navigation bar's:
            // an item is followed once the first row is behind the bar. Any
            // later would do, and this needs no inset to be known.
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.frame(in: .scrollView(axis: .vertical)).minY < 0
            } action: { isPassed in
                guard isEnabled else { return }
                reachesTop = isPassed
                header?.isPassed = isPassed
            }
            // Said again on every appearance. A new container replaces what
            // the one before it reported: a search's results after an earlier
            // one's, a genre's grid after the popular one, rows after tiles
            // when the text size becomes an accessibility one. A screen with
            // no such container, like Search's genre list, reports nothing,
            // and the last report stands until there is one. One coming back
            // from another tab says what it said before, which changes
            // nothing. Clearing on disappearance instead was tried: a tab
            // switch is a disappearance, the measurement does not change
            // across it, and so nothing set it again on the way back.
            .onAppear {
                guard isEnabled else { return }
                header?.isPassed = reachesTop
            }
    }
}
