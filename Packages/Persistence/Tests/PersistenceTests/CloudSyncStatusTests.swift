@testable import Persistence
import Testing

@MainActor
struct CloudSyncStatusTests {
    @Test func `sync that was off at launch has no status`() async {
        let status = await CloudSyncStatus.current(
            requestedAtLaunch: false,
            activeContainerIdentifier: "iCloud.example",
            isAccountAvailable: { _ in true },
        )
        #expect(status == nil)
    }

    @Test func `a store that opened without sync never asks CloudKit about the account`() async {
        var asked = false
        let status = await CloudSyncStatus.current(
            requestedAtLaunch: true,
            activeContainerIdentifier: nil,
            isAccountAvailable: { _ in
                asked = true
                return true
            },
        )
        #expect(status == .unavailable)
        #expect(asked == false)
    }

    @Test func `an open with sync and an account is syncing`() async {
        var askedAbout: String?
        let status = await CloudSyncStatus.current(
            requestedAtLaunch: true,
            activeContainerIdentifier: "iCloud.example",
            isAccountAvailable: { identifier in
                askedAbout = identifier
                return true
            },
        )
        #expect(status == .syncing)
        #expect(askedAbout == "iCloud.example")
    }

    @Test func `an open with sync and no account is signed out`() async {
        let status = await CloudSyncStatus.current(
            requestedAtLaunch: true,
            activeContainerIdentifier: "iCloud.example",
            isAccountAvailable: { _ in false },
        )
        #expect(status == .signedOut)
    }
}
