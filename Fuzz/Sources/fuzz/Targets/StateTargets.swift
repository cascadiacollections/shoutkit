import AudioLevels
import Foundation
@testable import NowPlayingActivityCore
@testable import Persistence
import RadioDirectory

/// A MetricKit payload's JSON. Apple writes these, but the app stores each one
/// and parses it again on every later read, so one it cannot take would crash
/// the Diagnostics screen for good.
let diagnosticsTarget = FuzzTarget(
    name: "diagnostics",
    summary: "DiagnosticsMetricSummaryExtractor on any JSON",
) { input in
    let received = Date(timeIntervalSince1970: 1_800_000_000)
    guard let summary = DiagnosticsMetricSummaryExtractor.summary(from: input.restData, receivedAt: received) else {
        return
    }
    require(summary.launch != nil || summary.networkTransactions.isEmpty == false, "a summary of nothing")
    if let launch = summary.launch {
        require(launch.timeToFirstDrawSampleCount >= 0 && launch.resumeSampleCount >= 0, "negative sample count")
    }
    for transaction in summary.networkTransactions {
        _ = transaction.logMessage
    }
}

/// The two JSON files the app leaves in the App Group for the widget.
let widgetSnapshotTarget = FuzzTarget(
    name: "widget-snapshot",
    summary: "the widget's App Group files with any content, and the reload policy",
) { input in
    let directory = scratchDirectory.appendingPathComponent("widget", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    NowPlayingWidgetStore.directoryURLOverride = directory
    QuickPlayFavoritesStore.directoryURLOverride = directory
    let body = input.restData
    guard (try? body.write(to: directory.appendingPathComponent("now-playing.json"))) != nil,
          (try? body.write(to: directory.appendingPathComponent("favorites.json"))) != nil
    else { return }

    let favorites = QuickPlayFavoritesStore.load()
    if let first = favorites.first {
        require(QuickPlayFavoritesStore.station(matching: nil, in: favorites) == first, "unset tile is not the first")
        require(
            QuickPlayFavoritesStore.station(matching: first.id, in: favorites)?.id == first.id,
            "a configured tile opened another station",
        )
        require(QuickPlayFavoritesStore.save(favorites), "favorites did not save")
        require(QuickPlayFavoritesStore.load() == favorites, "favorites changed when saved and loaded again")
    }

    guard let snapshot = NowPlayingWidgetStore.load() else { return }
    let now = snapshot.updatedAt.addingTimeInterval(60)
    // Past this, a Double cannot tell a date from the one a minute later.
    let isRepresentable = abs(snapshot.updatedAt.timeIntervalSinceReferenceDate) < 1e12
    if isRepresentable, snapshot.isShowable(at: now) {
        require(snapshot.status != .stopped, "a stopped snapshot is showable")
        require(snapshot.expiresAt > now, "showable after it expired")
    }
    if let artwork = URL(string: snapshot.deepLinkURLString) {
        let token = NowPlayingWidgetStore.token(for: artwork)
        require(token.isEmpty == false && token.allSatisfy(\.isHexDigit), "token \(quoted(token))")
    }
    require(
        NowPlayingWidgetReloadPolicy.decide(previous: snapshot, next: snapshot, lastReload: nil, now: now) == .skip,
        "a heartbeat asked for a reload",
    )
    for lastReload in [nil, now.addingTimeInterval(-30)] {
        let decision = NowPlayingWidgetReloadPolicy.decide(
            previous: nil,
            next: snapshot,
            lastReload: lastReload,
            now: now,
        )
        if isRepresentable, case let .reloadAt(date) = decision {
            require(date > now, "a reload scheduled for no later than now")
        }
    }
    require(NowPlayingWidgetStore.save(snapshot), "snapshot did not save")
    require(NowPlayingWidgetStore.load() == snapshot, "snapshot changed when saved and loaded again")
}

/// Any sequence of plays, dismissals and undos on the Recently Played teaser.
let teaserStateTarget = FuzzTarget(
    name: "teaser-state",
    summary: "RecentlyPlayedTeaserState keeps its bounds under any edit sequence",
) { input in
    var input = input
    let capacity = input.int(in: 1 ... 6)
    var state = RecentlyPlayedTeaserState(capacity: capacity)
    // History is newest first and holds each station once.
    var history: [Station.ID] = []

    while input.isEmpty == false {
        let id = Station.ID("s\(input.int(in: 0 ... 9))")
        switch input.int(in: 0 ... 3) {
        case 0:
            let previousTop = history.first
            history.removeAll { $0 == id }
            history.insert(id, at: 0)
            state.sync(withVisibleIDsNewestFirst: history)
            // Playing the station already on top is not a new play, so one
            // dismissed from the teaser stays dismissed.
            if previousTop != id {
                require(state.displayedIDs.first == id, "the station just played is not first")
            }
        case 1:
            history.removeAll { $0 == id }
            state.sync(withVisibleIDsNewestFirst: history)
        case 2:
            state.remove(id)
            require(state.displayedIDs.contains(id) == false, "a dismissed station is still shown")
        default:
            state.restore(id, at: input.int(in: 0 ... 7) - 1)
        }
        require(state.displayedIDs.count <= capacity, "\(state.displayedIDs.count) shown for a capacity of \(capacity)")
        require(Set(state.displayedIDs).count == state.displayedIDs.count, "a station is shown twice")
        if history.isEmpty {
            // Guard only what the type promises: an empty history empties it
            // at the next sync.
            state.sync(withVisibleIDsNewestFirst: history)
            require(state.displayedIDs.isEmpty, "stations shown with no history")
        }
    }
}

/// Levels of any value, including the NaN and infinity a bad sample produces.
let audioLevelsTarget = FuzzTarget(
    name: "audio-levels",
    summary: "AudioLevels, AutoGain and PeakHold stay in range for real levels",
) { input in
    var input = input
    let bandCount = input.int(in: 0 ... 32)
    let target = input.int(in: 0 ... 40) - 4
    var gain = AutoGain()
    var hold = PeakHold(bandCount: bandCount)
    var now = ContinuousClock.now
    // The analyzer only ever produces levels in 0...1. Anything else is taken
    // without trapping, but one infinite level raises the gain reference for
    // good, so the range checks stop at the first such level.
    var onlyRealLevels = true

    while input.isEmpty == false {
        let levels = AudioLevels(bands: (0 ..< bandCount).map { _ in input.float() })
        now += .milliseconds(input.int(in: 0 ... 255) * 8)

        let resampled = levels.resampled(to: target)
        require(
            resampled.bands.count == (target <= 0 ? 0 : min(target, bandCount)),
            "\(bandCount) bands resampled to \(target) gave \(resampled.bands.count)",
        )
        let scaled = gain.apply(to: levels, at: now)
        hold.update(with: scaled, at: now)
        require(scaled.bands.count == bandCount && hold.peaks.count == bandCount, "band count changed")

        // The meter draws these as bar heights. For levels a real analysis
        // can produce, they must stay drawable.
        onlyRealLevels = onlyRealLevels && levels.bands.allSatisfy { $0.isFinite && $0 >= 0 }
        guard onlyRealLevels else { continue }
        require(gain.reference.isFinite && gain.reference >= AutoGain.minimumReference, "reference \(gain.reference)")
        require(scaled.bands.allSatisfy { $0 >= 0 && $0 <= 1 }, "scaled level out of 0...1: \(scaled.bands)")
        if let loudest = levels.bands.max(), let resampledLoudest = resampled.bands.max() {
            require(resampledLoudest == loudest, "resampling lost the loudest band")
        }
    }
}
