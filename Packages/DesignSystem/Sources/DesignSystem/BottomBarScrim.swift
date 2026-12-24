import SwiftUI

public extension View {
    /// Fades a scrolling screen into its own background where the tab bar and
    /// the mini-player float over it.
    ///
    /// Both bars are glass over whatever scrolls under them, and over station
    /// artwork their labels measured 2.0:1 ("Last played" on a pink tile) and
    /// 2.8:1 (a tab label on a yellow one). The system's answer is a scroll
    /// edge effect. Its soft style leaves the content legible, which is the
    /// problem; its hard style fixed the labels and drew a hairline across
    /// the screen with a flat band under it, which cut a line of text in half
    /// wherever it fell. This is the fade between the two: the content
    /// dissolves over a few points and the bars sit on the page's colour, so
    /// there is no edge to cut anything.
    ///
    /// Apply it to the scroll view itself, so the overlay sees the bars as
    /// its bottom safe area.
    ///
    /// The content is given the fade's height as a bottom margin. Without it
    /// the end of a list came to rest under the fade, and the last row's
    /// caption stayed washed out however far it was scrolled.
    func bottomBarScrim() -> some View {
        contentMargins(.bottom, BottomBarScrim.fade, for: .scrollContent)
            .overlay { BottomBarScrim() }
    }
}

private struct BottomBarScrim: View {
    /// How far above the bars the content starts to fade.
    static let fade: CGFloat = 36

    /// A bottom inset smaller than this is the home indicator alone, with no
    /// bar to protect, and the content should run to the edge.
    private static let minimumBarHeight: CGFloat = 44

    var body: some View {
        GeometryReader { proxy in
            let bars = proxy.safeAreaInsets.bottom
            if bars >= Self.minimumBarHeight {
                let height = Self.fade + bars
                LinearGradient(
                    stops: [
                        .init(color: Color.shoutKitBackground.opacity(0), location: 0),
                        // Opaque from the top of the bars down. At 96% a row
                        // of artwork still showed through as three grey
                        // squares behind the tab bar.
                        .init(color: Color.shoutKitBackground, location: Self.fade / height),
                        .init(color: Color.shoutKitBackground, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom,
                )
                .frame(height: height)
                // Past the reader's own bottom edge, into the safe area the
                // bars occupy. Nothing clips it there.
                .offset(y: proxy.size.height - Self.fade)
            }
        }
        // Measured against the bars, not the keyboard: with the keyboard up
        // there is no bar showing and nothing above it should fade.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
