/// Whether Now Playing should play the glow after a sleep timer is started.
///
/// The glow is feedback for the listener choosing a duration. Cancelling the
/// timer is the opposite action, so it stays still. Reduce Motion skips the
/// animation entirely. Countdown ticks and the timer firing never reach this
/// check: the view only asks after a tap that starts a duration.
public enum SleepTimerGlow: Sendable {
    public static func shouldPlay(started: Bool, reduceMotion: Bool) -> Bool {
        started && reduceMotion == false
    }
}
