import SwiftUI

/// The handle at the top of the Now Playing sheet, drawn by the sheet.
///
/// The system's follows the device's appearance, not this sheet's: in light
/// mode it is a dark pill, and on a stage held dark it measured 1.9:1 to
/// 3.0:1. This one is white at 60%, 3.1:1 or better on every backdrop the
/// stage allows.
///
/// It is over the sheet and not in its content, so it is there in every state
/// (side by side, "Nothing Playing") and does not scroll away at the
/// accessibility sizes. And it is a button: the sheet has no other control
/// that closes it without stopping the stream, and the system's handle was
/// what Voice Control, Switch Control and a keyboard had to aim at.
struct NowPlayingGrabber: View {
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            Capsule()
                .fill(.white.opacity(0.6))
                .frame(width: 36, height: 5)
                .padding(.top, Self.topInset)
                .frame(width: 88, height: 44, alignment: .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Close", bundle: .module))
        .accessibilityIdentifier("nowPlaying.close")
    }

    /// Where the system puts its own.
    private static let topInset: CGFloat = 5
}
