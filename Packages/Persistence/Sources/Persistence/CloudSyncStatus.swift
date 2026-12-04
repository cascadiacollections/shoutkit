import CloudKit
import Foundation

/// What iCloud sync is doing in this launch, for a line under the switch.
///
/// The switch (``SettingsStore/isICloudSyncEnabled``) records what the listener
/// asked for. Three things can make the outcome differ without an error anyone
/// sees: an unsigned build never asks for sync, an open with sync that throws
/// falls back to a local store, and a device with no iCloud account syncs
/// nothing.
public enum CloudSyncStatus: Equatable, Sendable {
    /// The store opened with sync and the device has an iCloud account.
    case syncing
    /// The store opened with sync, and no iCloud account is available.
    case signedOut
    /// Sync was asked for and the store opened without it.
    case unavailable

    /// The status of this launch, or `nil` when sync was off at launch, which
    /// the switch already says.
    ///
    /// - Parameters:
    ///   - requestedAtLaunch: ``SettingsStore/isICloudSyncEnabledAtLaunch``.
    ///     Not the live setting: a change to the switch does nothing until the
    ///     next launch.
    ///   - activeContainerIdentifier: The container the store opened with, or
    ///     `nil` if it opened without sync.
    ///   - isAccountAvailable: Asks CloudKit whether the device has an iCloud
    ///     account. **Only called with a container the store opened with**,
    ///     because CloudKit ends a process that names a container its
    ///     entitlements do not grant, which includes every unsigned build.
    @MainActor
    public static func current(
        requestedAtLaunch: Bool,
        activeContainerIdentifier: String? = ShoutKitModelContainer.activeCloudKitContainerIdentifier,
        isAccountAvailable: (String) async -> Bool = CloudSyncStatus.isAccountAvailable(containerIdentifier:),
    ) async -> CloudSyncStatus? {
        guard requestedAtLaunch else { return nil }
        guard let activeContainerIdentifier else { return .unavailable }
        return await isAccountAvailable(activeContainerIdentifier) ? .syncing : .signedOut
    }

    /// `false` for every answer other than "available", a failed query
    /// included: restricted, temporarily unavailable and unknown all mean
    /// nothing is syncing right now.
    public static func isAccountAvailable(containerIdentifier: String) async -> Bool {
        let status = try? await CKContainer(identifier: containerIdentifier).accountStatus()
        return status == .available
    }
}
