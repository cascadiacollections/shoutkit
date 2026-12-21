/// Toast copy and trigger for starting a sleep timer.
///
/// The toast is feedback for a duration the listener just chose. The
/// countdown appearing on the timer control is easy to miss, so the
/// confirmation is named in full. Cancelling the timer stays silent.
/// Countdown ticks and the timer firing never reach this check: the view
/// only asks after a tap that starts a duration. Reduce Motion does not
/// hide the toast; it only skips the slide.
public enum SleepTimerToast: Sendable {
    public static func shouldShow(started: Bool) -> Bool {
        started
    }

    public static func message(minutes: Int) -> String {
        "Sleep timer set for \(minutes) min"
    }
}
