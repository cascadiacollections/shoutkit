import SwiftUI

/// The measurements the genre chips, the filter control and "More Genres"
/// share, so the three line up and each is a full-size target.
///
/// They were not. A chip and the filter control were 32.6 pt tall, rows of
/// chips repeated every 42 pt, and "More Genres" was a line of text about
/// 16 pt tall. Nothing reached the 44 pt minimum, and the rows were too close
/// for a chip to borrow the difference from the gap. The numbers here are
/// chosen together: a control about 36 pt tall, rows 8 pt apart, and a target
/// that reaches half of that gap past the control's edge on each side, which
/// is 44 pt of target on a 44 pt pitch with no two targets sharing a point.
///
/// `nonisolated` because these are plain numbers and `ChipFlowLayout`, which
/// is not on the main actor, is handed one of them.
nonisolated enum ChipMetrics {
    /// Floor for a control's label, not its height: a floor grows with
    /// Dynamic Type where a fixed height would clip. The glass button styles
    /// add their own vertical padding around the label (about 7 pt a side at
    /// this control size), which puts a control at about 36 pt at the default
    /// text size.
    static let labelMinHeight: CGFloat = 22

    /// The gap between rows of chips.
    static let rowSpacing: CGFloat = 8

    /// How far above and below its drawn edge a control can be tapped. Half
    /// the row gap, so the targets of two rows meet in the middle of the gap
    /// and never overlap, whatever the rows' heights turn out to be.
    static let targetOutset: CGFloat = rowSpacing / 2
}

extension View {
    /// Lets a glass button be tapped `ChipMetrics.targetOutset` above and
    /// below the shape it draws, without growing the shape or the layout.
    ///
    /// The extra target is a clear view behind the button rather than a
    /// `contentShape` on it. Where a system glass button can be hit is decided
    /// inside its style, and a shape applied from out here is not promised to
    /// reach the gesture in there. A sibling behind the button is: a tap the
    /// button does not claim falls through to it, and it does what the button
    /// does. It is hidden from accessibility so VoiceOver and UI automation
    /// still find one control.
    ///
    /// The negative padding is what keeps it out of the layout. A background
    /// is offered its view's size; padding it by a negative amount hands the
    /// clear view that much more, while the button's own frame, and so the
    /// spacing around it, stays what it was.
    func chipTouchTarget(perform action: @escaping () -> Void) -> some View {
        background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: action)
                .accessibilityHidden(true)
                .padding(.vertical, -ChipMetrics.targetOutset)
        }
    }
}
