import Foundation
import Observation

/// App-wide user preferences, UserDefaults-backed. Kept in Persistence (not a
/// feature package) because the composition root consults it — e.g. the
/// play-reporting hook checks ``isPlayReportingEnabled`` before calling out.
@MainActor
@Observable
public final class SettingsStore {
    private enum Keys {
        static let playReporting = DefaultsKey<Bool>.plist("settings.playReportingEnabled", default: true)
        static let albumArt = DefaultsKey<Bool>.plist("settings.albumArtEnabled", default: true)
        static let diagnosticsSharing = DefaultsKey<Bool>.plist("settings.diagnosticsSharingEnabled", default: false)
        static let equalizerPreset = DefaultsKey<Int>.plist("settings.equalizerPresetRawValue", default: 0)
        static let streamLooping = DefaultsKey<Bool>.plist("settings.streamLoopingEnabled", default: false)
        static let spatialAudio = DefaultsKey<Bool>.plist("settings.spatialAudioEnabled", default: false)
        static let visualizer = DefaultsKey<Bool>.plist("settings.visualizerEnabled", default: true)
        static let iCloudSync = DefaultsKey<Bool>.plist("settings.iCloudSyncEnabled", default: true)
    }

    /// Whether plays are reported to Radio-Browser (station UUID only, per that
    /// project's etiquette). Defaults to on — the report is anonymous and keeps
    /// the community directory's popularity ranking healthy — but the README
    /// privacy story promises this is the user's call, hence the toggle.
    public var isPlayReportingEnabled: Bool {
        didSet { defaults.set(isPlayReportingEnabled, for: Keys.playReporting) }
    }

    /// Whether the app fetches album artwork from the iTunes Search API when
    /// track metadata is available and uses it in the Now Playing UI. Defaults
    /// to on. Opt-out is provided for users who prefer station artwork only or
    /// who want to avoid the supplemental iTunes network request.
    public var isAlbumArtEnabled: Bool {
        didSet { defaults.set(isAlbumArtEnabled, for: Keys.albumArt) }
    }

    /// Whether anonymous diagnostics payloads from Apple's MetricKit may be
    /// collected locally on-device for later export/debugging. Defaults to off.
    public var isDiagnosticsSharingEnabled: Bool {
        didSet { defaults.set(isDiagnosticsSharingEnabled, for: Keys.diagnosticsSharing) }
    }

    /// The last equalizer preset applied, stored as `EqualizerPreset.rawValue`
    /// (an `Int`) rather than the `Playback` package's enum type itself —
    /// `Persistence` doesn't depend on `Playback`, and this keeps it that way.
    /// Defaults to `0`, `EqualizerPreset.normal`'s raw value (flat, no EQ).
    public var equalizerPresetRawValue: Int {
        didSet { defaults.set(equalizerPresetRawValue, for: Keys.equalizerPreset) }
    }

    /// Whether a station that broadcasts a fixed-length programme — NPR's hourly
    /// newscast is the case this exists for — starts over when it finishes
    /// instead of stopping. Defaults to off: playing once is what a broadcast
    /// with an end means, and repeating it is a choice the listener makes. Has no
    /// effect on continuous live streams, which never end on their own.
    public var isStreamLoopingEnabled: Bool {
        didSet { defaults.set(isStreamLoopingEnabled, for: Keys.streamLooping) }
    }

    /// Whether the active stream is rendered through a head-tracked binaural
    /// virtualization effect over headphones, when the active playback engine
    /// supports it (`AVPlayer`-backed engines, including the watch companion,
    /// do not). Defaults to off: it's a hardware-dependent, opt-in effect, not
    /// a correctness fix everyone should get automatically.
    public var isSpatialAudioEnabled: Bool {
        didSet { defaults.set(isSpatialAudioEnabled, for: Keys.spatialAudio) }
    }

    /// Whether Now Playing and the mini player show the live level meter, when
    /// the active engine can meter (the watch's `AVPlayer` engine cannot).
    /// Defaults to on: it is the screen's sign of life. Reduce Motion hides it
    /// regardless.
    public var isVisualizerEnabled: Bool {
        didSet { defaults.set(isVisualizerEnabled, for: Keys.visualizer) }
    }

    /// Whether favorites, recents and recently heard tracks sync through the
    /// listener's private iCloud database. Defaults to on, as the system's own
    /// apps do. Read once, when the model container is built, so a change
    /// takes effect at the next launch.
    public var isICloudSyncEnabled: Bool {
        didSet { defaults.set(isICloudSyncEnabled, for: Keys.iCloudSync) }
    }

    /// What ``isICloudSyncEnabled`` was when this store was created. The app
    /// creates one store, at launch, just before it builds the model
    /// container, so this is the value the running container was built from.
    public let isICloudSyncEnabledAtLaunch: Bool

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isPlayReportingEnabled = defaults.value(for: Keys.playReporting)
        isAlbumArtEnabled = defaults.value(for: Keys.albumArt)
        isDiagnosticsSharingEnabled = defaults.value(for: Keys.diagnosticsSharing)
        equalizerPresetRawValue = defaults.value(for: Keys.equalizerPreset)
        isStreamLoopingEnabled = defaults.value(for: Keys.streamLooping)
        isSpatialAudioEnabled = defaults.value(for: Keys.spatialAudio)
        isVisualizerEnabled = defaults.value(for: Keys.visualizer)
        let syncsWithICloud: Bool = defaults.value(for: Keys.iCloudSync)
        isICloudSyncEnabled = syncsWithICloud
        isICloudSyncEnabledAtLaunch = syncsWithICloud
    }
}
