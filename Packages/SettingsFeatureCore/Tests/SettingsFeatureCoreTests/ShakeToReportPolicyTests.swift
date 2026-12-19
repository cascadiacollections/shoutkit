// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
@testable import SettingsFeatureCore
import Testing

struct ShakeToReportPolicyTests {
    @Test func `debug builds default shake to report on`() {
        #expect(
            ShakeToReportPolicy.defaultEnabled(
                isDebugBuild: true,
                receiptLastPathComponent: "receipt",
            ) == true,
        )
    }

    @Test func `sandbox receipts default shake to report on`() {
        #expect(ShakeToReportPolicy.isTestFlight(receiptLastPathComponent: "sandboxReceipt") == true)
        #expect(
            ShakeToReportPolicy.defaultEnabled(
                isDebugBuild: false,
                receiptLastPathComponent: "sandboxReceipt",
            ) == true,
        )
    }

    @Test func `release receipts default shake to report off`() {
        #expect(ShakeToReportPolicy.isTestFlight(receiptLastPathComponent: "receipt") == false)
        #expect(
            ShakeToReportPolicy.defaultEnabled(
                isDebugBuild: false,
                receiptLastPathComponent: "receipt",
            ) == false,
        )
        #expect(
            ShakeToReportPolicy.defaultEnabled(
                isDebugBuild: false,
                receiptLastPathComponent: nil,
            ) == false,
        )
    }

    @Test func `a stored toggle overrides the build default`() {
        #expect(ShakeToReportPolicy.isEnabled(stored: false, defaultEnabled: true) == false)
        #expect(ShakeToReportPolicy.isEnabled(stored: true, defaultEnabled: false) == true)
        #expect(ShakeToReportPolicy.isEnabled(stored: nil, defaultEnabled: true) == true)
        #expect(ShakeToReportPolicy.isEnabled(stored: nil, defaultEnabled: false) == false)
    }
}

struct ShakeToReportTriggerGateTests {
    @Test func `a shake is ignored when the feature is off`() {
        var gate = ShakeToReportTriggerGate()
        let accepted = gate.acceptShake(at: Date(), isEnabled: false)
        #expect(accepted == false)
        #expect(gate.isReportPresented == false)
    }

    @Test func `a shake is ignored while the report sheet is already presented`() {
        var gate = ShakeToReportTriggerGate(isReportPresented: true)
        let accepted = gate.acceptShake(at: Date(), isEnabled: true)
        #expect(accepted == false)
    }

    @Test func `rapid shakes inside the cooldown are ignored`() {
        var gate = ShakeToReportTriggerGate(cooldown: 2)
        let start = Date(timeIntervalSince1970: 1000)
        let firstShake = gate.acceptShake(at: start, isEnabled: true)
        #expect(firstShake)
        gate.reportDismissed()
        let secondShake = gate.acceptShake(at: start.addingTimeInterval(1.5), isEnabled: true)
        #expect(secondShake == false)
        let thirdShake = gate.acceptShake(at: start.addingTimeInterval(2), isEnabled: true)
        #expect(thirdShake)
    }

    @Test func `manual open works when shake is off and still deduplicates`() {
        var gate = ShakeToReportTriggerGate()
        let firstOpen = gate.acceptManualOpen()
        #expect(firstOpen)
        let secondOpen = gate.acceptManualOpen()
        #expect(secondOpen == false)
        gate.reportDismissed()
        let reopen = gate.acceptManualOpen()
        #expect(reopen)
    }
}
