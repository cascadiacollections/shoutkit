import DesignSystem
import Playback
import PlayerFeatureCore
import Pow
import SwiftUI

/// The sleep-timer control, split out of ``NowPlayingView``.
///
/// A real seam, not a line-count dodge: everything here is the timer's own
/// menu, label, countdown and VoiceOver value, and none of it is referenced by
/// the rest of the screen beyond the single `sleepTimerButton` the transport
/// row places. Same reasoning as `PlaybackController+Internals` — see
/// `CONTRIBUTING.md` on splitting rather than disabling `type_body_length`.
extension NowPlayingView {
    /// Placed by `transportControls` in `NowPlayingView.swift`, so this one
    /// is internal; everything below it is this file's own business.
    @ViewBuilder
    var sleepTimerButton: some View {
        if let sleepTimer {
            // The countdown and the VoiceOver value share one clock. The
            // timeline exists only while the timer is running and the scene
            // is foreground-active: a 1 Hz tick behind a locked screen is a
            // wakeup a second that nobody can see. The fire itself is the
            // timer's own task, not this view.
            SleepTimerCountdown(isTimerActive: sleepTimer.isActive) { date in
                sleepTimerMenu(sleepTimer, asOf: date)
            }
        } else {
            Color.clear.frame(width: 44, height: 44)
        }
    }

    private func sleepTimerMenu(_ sleepTimer: SleepTimer, asOf date: Date) -> some View {
        Menu {
            if sleepTimer.isActive {
                Button("Cancel Timer", systemImage: "moon.zzz", role: .destructive) {
                    sleepTimer.cancel()
                }
            }
            ForEach([15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") {
                    sleepTimer.start(duration: TimeInterval(minutes * 60))
                    if SleepTimerGlow.shouldPlay(started: true, reduceMotion: reduceMotion) {
                        sleepTimerGlowTrigger += 1
                    }
                    if SleepTimerToast.shouldShow(started: true) {
                        sleepTimerToastMessage = SleepTimerToast.message(minutes: minutes)
                    }
                }
            }
        } label: {
            sleepTimerLabel(sleepTimer, asOf: date)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.glass)
        // A circle the size of the heart while idle, so the play capsule
        // between them is centred on the screen. A capsule once it is running:
        // the label then carries a countdown and has to be allowed to grow.
        .buttonBorderShape(sleepTimer.isActive ? .capsule : .circle)
        // Shares the transport row's namespace, declared on `NowPlayingView`.
        // This is the control the whole change is for: with the button's glass
        // registered in the row's container, the duration menu grows out of the
        // control and settles back into it, instead of cross-fading a separate
        // panel over the top of it. The ID has to be stable across countdown
        // ticks — it is, because it doesn't depend on `date` or on whether
        // the timer is running.
        .glassEffectID(TransportGlassID.sleepTimer, in: transportGlass)
        .changeEffect(
            .glow(color: artworkAccent ?? .shoutKitHighlight),
            value: sleepTimerGlowTrigger,
            isEnabled: reduceMotion == false,
        )
        .confirmationSparkle(
            trigger: sleepTimerGlowTrigger,
            color: artworkAccent ?? .shoutKitHighlight,
            reduceMotion: reduceMotion,
        )
        .accessibilityLabel(sleepTimer.isActive ? "Sleep timer running" : "Sleep timer")
        .accessibilityValue(sleepTimerValue(sleepTimer, asOf: date))
    }

    /// How much of the sleep timer is left, for VoiceOver. Until this existed the
    /// remaining time was on screen and nowhere else — the button announced
    /// "sleep timer running" and stopped, so the one number that matters was
    /// available only to people who could read the countdown.
    ///
    /// Minute-granular, and rounded up, on purpose. The visible label ticks every
    /// second; an accessibility value that did the same would make VoiceOver
    /// re-announce a focused button once a second, which is worse than saying
    /// nothing. Rounding up also stops it reporting "0 minutes" while audio is
    /// still playing.
    private func sleepTimerValue(_ sleepTimer: SleepTimer, asOf date: Date) -> Text {
        guard let remaining = sleepTimer.remaining(asOf: date) else {
            // Not localized because it is never spoken: an empty value is
            // omitted by VoiceOver, which is what an idle timer should read as.
            return Text(verbatim: "")
        }
        let minutes = max(1, Int((remaining / 60).rounded(.up)))
        return Text("\(minutes) minutes remaining")
    }

    @ViewBuilder
    private func sleepTimerLabel(_ sleepTimer: SleepTimer, asOf date: Date) -> some View {
        if let remaining = sleepTimer.remaining(asOf: date) {
            HStack(spacing: 4) {
                Image(systemName: "moon.zzz.fill")
                Text(Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond)))
                    .font(.footnote.monospacedDigit())
            }
            .foregroundStyle(.tint)
        } else {
            Image(systemName: "moon.zzz")
                .foregroundStyle(.primary)
        }
    }
}

/// Counts down only while the scene is foreground-active. While the app is
/// backgrounded for audio the label stays on the last date it was given, and
/// the timeline is not in the hierarchy, so it does not schedule a tick.
private struct SleepTimerCountdown<Content: View>: View {
    let isTimerActive: Bool
    @ViewBuilder var content: (Date) -> Content

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if isTimerActive, scenePhase == .active {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                content(timeline.date)
            }
        } else {
            content(.now)
        }
    }
}
