// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import SettingsFeatureCore
import SwiftUI
import UIKit

/// In-app problem report. Nothing leaves the device until the listener shares
/// the text or opens a GitHub issue.
struct ProblemReportView: View {
    @Bindable var controller: ShakeToReportController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var isSharing = false

    var body: some View {
        NavigationStack {
            Form {
                descriptionSection
                screenshotSection
                summarySection
                deliverySection
            }
            .navigationTitle("Report a Problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $isSharing) {
                ActivityShareSheet(items: shareItems)
            }
        }
    }

    private var descriptionSection: some View {
        Section {
            TextField("What went wrong?", text: $controller.userDescription, axis: .vertical)
                .lineLimit(3 ... 6)
        } header: {
            Text("Description")
        }
    }

    @ViewBuilder
    private var screenshotSection: some View {
        if let data = controller.screenshotPNG, let image = UIImage(data: data) {
            Section {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel("Screenshot preview")
                Toggle("Include screenshot", isOn: $controller.includesScreenshot)
            } header: {
                Text("Screenshot")
            }
        }
    }

    private var summarySection: some View {
        Section {
            Text(attachmentSummary)
            if controller.isCollectingLogs {
                Text("Collecting recent logs…")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("What will be attached")
        } footer: {
            Text("Nothing is sent automatically. MetricKit diagnostics stay on this device.")
        }
    }

    private var deliverySection: some View {
        Section {
            Button("Share Report", systemImage: "square.and.arrow.up") {
                isSharing = true
            }
            Button("Open GitHub Issue", systemImage: "ladybug") {
                openURL(GitHubIssueURLBuilder.url(for: controller.reportContext()))
            }
        } footer: {
            Text("""
            GitHub cannot take the screenshot from this link. Attach it on the issue \
            page if you want it included.
            """)
        }
    }

    private var attachmentSummary: String {
        let lines = controller.logText.split(separator: "\n", omittingEmptySubsequences: true)
        return DiagnosticReportFormatter.attachmentSummary(
            includesScreenshot: controller.includesScreenshot && controller.screenshotPNG != nil,
            logLineCount: lines.count,
        )
    }

    private var shareItems: [Any] {
        var items: [Any] = [DiagnosticReportFormatter.shareText(for: controller.reportContext())]
        let includeShot = controller.includesScreenshot
        if includeShot, let data = controller.screenshotPNG, let image = UIImage(data: data) {
            items.append(image)
        }
        return items
    }
}

/// System share sheet for the report text and optional screenshot.
private struct ActivityShareSheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}
