import PopupView
import SwiftUI

extension View {
    /// Brief floating confirmation for an outcome that is not right under
    /// the tap. Reduce Motion skips the slide and keeps the toast. The
    /// popup does not become key, so VoiceOver focus stays on the control.
    func confirmationToast(
        message: Binding<String?>,
        reduceMotion: Bool,
    ) -> some View {
        popup(item: message) { text in
            ConfirmationToastBanner(message: text)
        } customize: {
            $0
                .type(.floater(verticalPadding: 12, horizontalPadding: 16, useSafeAreaInset: true))
                .position(.top)
                .displayMode(.window)
                .autohideIn(2)
                .becomesKeyWindow(false)
                .allowTapThroughBG(true)
                .closeOnTap(true)
                .dragToDismiss(true)
                .appearFrom(reduceMotion ? Popup.AppearAnimation.none : .topSlide)
                .disappearTo(reduceMotion ? Popup.AppearAnimation.none : .topSlide)
        }
    }
}

private struct ConfirmationToastBanner: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .accessibilityAddTraits(.isStaticText)
            .onAppear {
                AccessibilityNotification.Announcement(message).post()
            }
    }
}
