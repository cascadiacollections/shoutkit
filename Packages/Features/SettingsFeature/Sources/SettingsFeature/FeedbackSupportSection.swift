// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Feedback rows, split out of `SettingsView` so that view stays under
/// SwiftLint's `type_body_length` limit.
struct FeedbackSupportSection: View {
    @Bindable var shakeToReport: ShakeToReportController

    var body: some View {
        Section {
            Toggle(
                "Shake to Report",
                isOn: Binding(
                    get: { shakeToReport.isEnabled },
                    set: { shakeToReport.setEnabled($0) },
                ),
            )
            Button("Report a Problem", systemImage: "exclamationmark.bubble") {
                shakeToReport.openFromSettings()
            }
            Link(destination: ProjectLinks.issues) {
                Label("Report an Issue", systemImage: "ladybug")
            }
            Link(destination: ProjectLinks.sponsors) {
                Label("Support ShoutKit", systemImage: "heart")
            }
        } header: {
            Text("Feedback & Support")
        } footer: {
            Text("""
            Shake to Report opens a problem report you can share yourself. Nothing is sent \
            automatically. ShoutKit is free software — everything works whether or not you \
            donate. On beta builds you can also send feedback by taking a screenshot in TestFlight.
            """)
        }
    }
}
