import Foundation
@testable import PlayerFeatureCore
import Testing

struct NowPlayingLayoutTests {
    /// `ShoutKitSpacing.large`, the value the view passes.
    private let spacing: CGFloat = 24

    private func layout(_ width: CGFloat, _ height: CGFloat, accessibility: Bool = false) -> NowPlayingLayout {
        NowPlayingLayout.choose(width: width, height: height, isAccessibilitySize: accessibility, spacing: spacing)
    }

    @Test func `portrait stacks`() {
        #expect(layout(402, 874) == .vertical)
    }

    @Test func `iPhone landscape goes side by side`() {
        #expect(layout(874, 402) == .sideBySide)
    }

    /// The #149 case: a resizable window only slightly wider than tall. Side by
    /// side would leave a 116 pt column, so the controls ran off the edge.
    @Test func `a barely landscape window stacks instead of overflowing`() {
        #expect(layout(420, 380) == .vertical)
    }

    @Test func `a short wide window goes side by side`() {
        #expect(layout(1000, 400) == .sideBySide)
    }

    /// The sheet's measured sizes on an iPhone Duo (iOS 27.3 simulator): the
    /// open inner screen, the same screen half open, and the closed outer
    /// screen. All three stack, so folding and unfolding with the player up
    /// never swaps one arrangement for the other.
    @Test(arguments: [(653.0, 627.0), (459.0, 627.0), (374.0, 636.0)])
    func `every iPhone Duo posture stacks`(width: Double, height: Double) {
        #expect(layout(CGFloat(width), CGFloat(height)) == .vertical)
    }

    /// The Duo's outer screen turned on its side is as short as any iPhone.
    @Test func `the iPhone Duo outer screen in landscape goes side by side`() {
        #expect(layout(636, 374) == .sideBySide)
    }

    /// Accessibility sizes stack on an iPhone in landscape too, where the
    /// column is the width of the screen and the text needs it.
    @Test func `the stack's column is limited except at accessibility text sizes`() {
        #expect(NowPlayingLayout.verticalColumnWidthLimit(isAccessibilitySize: false) == 440)
        #expect(NowPlayingLayout.verticalColumnWidthLimit(isAccessibilitySize: true) == nil)
    }

    @Test func `the column limit is wider than any iPhone's column in portrait`() {
        // 440 pt is the widest iPhone; 24 pt of padding either side.
        #expect(NowPlayingLayout.maximumVerticalColumnWidth >= 440 - 24 * 2)
    }

    /// The boundary: a container wider than tall stacks from this height up.
    @Test func `the minimum vertical height is inclusive`() {
        let height = NowPlayingLayout.minimumVerticalHeight
        #expect(layout(1000, height) == .vertical)
        #expect(layout(1000, height - 1) == .sideBySide)
    }

    @Test func `accessibility text sizes always stack`() {
        #expect(layout(874, 402, accessibility: true) == .vertical)
    }

    /// The boundary: exactly the minimum column is enough.
    @Test func `the minimum column width is inclusive`() {
        let height: CGFloat = 300
        let width = NowPlayingLayout.sideBySideArtworkSize(height: height)
            + spacing * 3 + NowPlayingLayout.minimumControlsColumnWidth
        #expect(layout(width, height) == .sideBySide)
        #expect(layout(width - 1, height) == .vertical)
    }

    @Test(arguments: [(100.0, 120.0), (250.0, 186.0), (400.0, 220.0)])
    func `artwork is clamped to 120 through 220`(height: Double, expected: Double) {
        #expect(NowPlayingLayout.sideBySideArtworkSize(height: CGFloat(height)) == CGFloat(expected))
    }
}
