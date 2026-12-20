// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
@testable import SettingsFeature
import Testing

@MainActor
struct ShakeToReportControllerTests {
    @Test func `current report publishes logs`() async throws {
        try await withFixture { fixture in
            let task = try fixture.open(.first)
            await fixture.logs.waitForStart(.first)
            fixture.expectLogs("", collecting: true)
            fixture.controller.userDescription = "Current draft"
            await fixture.complete(.first, with: "current logs", joining: task)
            fixture.expectLogs("current logs", collecting: false)
            #expect(fixture.controller.isReportPresented)
            #expect(fixture.controller.reportContext().userDescription == "Current draft")
            #expect(fixture.controller.screenshotPNG == Data([1]))
            #expect(fixture.controller.reportContext().includesScreenshot)
            #expect(fixture.controller.collectionTask == nil)
        }
    }

    @Test func `dismissed report finishes while replacement is pending`() async throws {
        try await withFixture { fixture in
            let (first, replacement) = try await fixture.openReplacement()
            await fixture.complete(.first, with: "old logs", joining: first)
            fixture.expectLogs("", collecting: true)
            fixture.expectReplacementDraft()
            #expect(fixture.controller.collectionTask != nil)
            await fixture.complete(.second, with: "replacement logs", joining: replacement)
            fixture.expectLogs("replacement logs", collecting: false)
        }
    }

    @Test func `dismissed report finishes after replacement`() async throws {
        try await withFixture { fixture in
            let (first, replacement) = try await fixture.openReplacement()
            await fixture.complete(.second, with: "replacement logs", joining: replacement)
            await fixture.complete(.first, with: "old logs", joining: first)
            fixture.expectLogs("replacement logs", collecting: false)
            fixture.expectReplacementDraft()
            #expect(fixture.controller.collectionTask == nil)
        }
    }

    @Test func `dismissed report finishes without replacement`() async throws {
        try await withFixture { fixture in
            let task = try fixture.open(.first)
            await fixture.logs.waitForStart(.first)
            fixture.controller.userDescription = "Discarded draft"
            fixture.controller.reportDismissed()
            await fixture.complete(.first, with: "discarded logs", joining: task)
            fixture.expectLogs("", collecting: false)
            #expect(!fixture.controller.isReportPresented)
            #expect(fixture.controller.reportContext().userDescription.isEmpty)
            #expect(fixture.controller.screenshotPNG == nil)
            #expect(!fixture.controller.includesScreenshot)
            #expect(!fixture.controller.reportContext().includesScreenshot)
            #expect(fixture.controller.collectionTask == nil)
        }
    }

    @Test func `reopening after completion starts with fresh draft and attachment`() async throws {
        try await withFixture { fixture in
            let first = try fixture.open(.first, byShake: true)
            await fixture.logs.waitForStart(.first)
            fixture.controller.userDescription = "First draft"
            fixture.controller.includesScreenshot = false
            await fixture.complete(.first, with: "first logs", joining: first)
            fixture.controller.reportDismissed()

            let replacement = try fixture.open(.second)
            await fixture.logs.waitForStart(.second)
            fixture.expectLogs("", collecting: true)
            #expect(fixture.controller.presentationHost == .settings)
            #expect(fixture.controller.reportContext().userDescription.isEmpty)
            #expect(fixture.controller.screenshotPNG == Data([2]))
            #expect(fixture.controller.includesScreenshot)
            #expect(fixture.controller.reportContext().includesScreenshot)
            await fixture.complete(.second, with: "", joining: replacement)
            fixture.expectLogs("", collecting: false)
        }
    }

    @Test func `duplicate triggers preserve active draft and collection`() async throws {
        try await withFixture { fixture in
            let task = try fixture.open(.first)
            await fixture.logs.waitForStart(.first)
            fixture.controller.userDescription = "Keep this draft"
            _ = try fixture.open(.first)
            _ = try fixture.open(.first, byShake: true)
            fixture.expectLogs("", collecting: true)
            #expect(fixture.controller.reportContext().userDescription == "Keep this draft")
            #expect(fixture.controller.screenshotPNG == Data([1]))
            #expect(fixture.controller.reportContext().includesScreenshot)
            #expect(fixture.screenshots.count == 1)
            await fixture.complete(.first, with: "original collection", joining: task)
            fixture.expectLogs("original collection", collecting: false)
        }
    }

    @Test func `only last of three reports can publish`() async throws {
        try await withFixture { fixture in
            let (first, second) = try await fixture.openReplacement()
            fixture.controller.reportDismissed()
            let third = try fixture.open(.third)
            await fixture.logs.waitForStart(.third)
            fixture.controller.userDescription = "Third draft"

            await fixture.complete(.second, with: "second logs", joining: second)
            fixture.expectLogs("", collecting: true)
            #expect(fixture.controller.collectionTask != nil)
            await fixture.complete(.third, with: "third logs", joining: third)
            await fixture.complete(.first, with: "first logs", joining: first)
            fixture.expectLogs("third logs", collecting: false)
            #expect(fixture.controller.reportContext().userDescription == "Third draft")
            #expect(fixture.controller.screenshotPNG == Data([3]))
            #expect(fixture.controller.reportContext().includesScreenshot)
        }
    }

    @Test(arguments: ["Recent logs could not be read on this device.", ""])
    func `stale fallback and empty results cannot publish`(_ staleResult: String) async throws {
        try await withFixture { fixture in
            let (first, replacement) = try await fixture.openReplacement()
            await fixture.complete(.second, with: "replacement logs", joining: replacement)
            await fixture.complete(.first, with: staleResult, joining: first)
            fixture.expectLogs("replacement logs", collecting: false)
            fixture.expectReplacementDraft()
        }
    }

    @Test func `replacement opens before dismissed task can start`() async throws {
        try await withFixture { fixture in
            let first = try fixture.open(.first)
            fixture.controller.reportDismissed()
            let replacement = try fixture.open(.second)

            // There was no suspension between the opens. Supply A's result even
            // if an obsolete task is skipped before it reaches the provider.
            await fixture.complete(.first, with: "old logs", joining: first)
            await fixture.logs.waitForStart(.second)
            fixture.expectLogs("", collecting: true)
            #expect(fixture.controller.collectionTask != nil)
            #expect(fixture.controller.reportContext().userDescription.isEmpty)
            #expect(fixture.controller.screenshotPNG == Data([2]))
            #expect(fixture.controller.reportContext().includesScreenshot)
            await fixture.complete(.second, with: "replacement logs", joining: replacement)
            fixture.expectLogs("replacement logs", collecting: false)
        }
    }

    private func withFixture(_ body: (Fixture) async throws -> Void) async throws {
        let fixture = try Fixture()
        do {
            try await body(fixture)
        } catch {
            await fixture.cleanUp()
            throw error
        }
        await fixture.cleanUp()
    }
}

private enum Request: Hashable, Sendable {
    case first, second, third

    @TaskLocal static var label: Self?
}

@MainActor
private final class ControlledLogs {
    private var started: Set<Request> = []
    private var startSignals: [Request: CheckedContinuation<Void, Never>] = [:]
    private var pending: [Request: CheckedContinuation<String, Never>] = [:]
    private var earlyResults: [Request: String] = [:]
    private var closed = false

    func collect() async -> String {
        guard let request = Request.label else {
            Issue.record("Collection started without a request label")
            return ""
        }
        guard !closed else { return "" }
        return await withCheckedContinuation { continuation in
            guard started.insert(request).inserted else {
                Issue.record("Collection started twice for the same request")
                continuation.resume(returning: "")
                return
            }
            if let result = earlyResults.removeValue(forKey: request) {
                continuation.resume(returning: result)
            } else {
                pending[request] = continuation
            }
            startSignals.removeValue(forKey: request)?.resume()
        }
    }

    func waitForStart(_ request: Request) async {
        await withCheckedContinuation { continuation in
            if started.contains(request) {
                continuation.resume()
            } else {
                startSignals[request] = continuation
            }
        }
    }

    func finish(_ request: Request, with result: String) {
        if let continuation = pending.removeValue(forKey: request) {
            continuation.resume(returning: result)
        } else {
            earlyResults[request] = result
        }
    }

    func close() {
        closed = true
        for continuation in pending.values {
            continuation.resume(returning: "")
        }
        pending.removeAll()
        earlyResults.removeAll()
    }
}

@MainActor
private final class ScreenshotProvider {
    private(set) var count = 0

    func capture() -> Data? {
        count += 1
        return Data([UInt8(count)])
    }
}

@MainActor
private final class Fixture {
    private let suiteName = "ShakeToReportControllerTests.\(UUID())"
    private let defaults: UserDefaults
    private var tasks: [Task<Void, Never>] = []

    let logs = ControlledLogs()
    let screenshots = ScreenshotProvider()
    let controller: ShakeToReportController

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        controller = ShakeToReportController(
            defaults: defaults,
            logProvider: logs.collect,
            screenshotProvider: screenshots.capture,
        )
        controller.setEnabled(true)
    }

    func open(_ request: Request, byShake: Bool = false) throws -> Task<Void, Never> {
        Request.$label.withValue(request) {
            if byShake {
                controller.handleShake()
            } else {
                controller.openFromSettings()
            }
        }
        let task = try #require(controller.collectionTask)
        tasks.append(task)
        return task
    }

    func openReplacement() async throws -> (Task<Void, Never>, Task<Void, Never>) {
        let first = try open(.first, byShake: true)
        await logs.waitForStart(.first)
        controller.reportDismissed()
        let replacement = try open(.second)
        await logs.waitForStart(.second)
        controller.userDescription = "Replacement draft"
        controller.includesScreenshot = false
        return (first, replacement)
    }

    func complete(_ request: Request, with result: String, joining task: Task<Void, Never>) async {
        logs.finish(request, with: result)
        await task.value
    }

    func expectLogs(_ expected: String, collecting: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(controller.logText == expected, sourceLocation: sourceLocation)
        #expect(controller.reportContext().logText == expected, sourceLocation: sourceLocation)
        #expect(controller.isCollectingLogs == collecting, sourceLocation: sourceLocation)
    }

    func expectReplacementDraft() {
        #expect(controller.isReportPresented)
        #expect(controller.presentationHost == .settings)
        #expect(controller.reportContext().userDescription == "Replacement draft")
        #expect(controller.screenshotPNG == Data([2]))
        #expect(!controller.includesScreenshot)
        #expect(!controller.reportContext().includesScreenshot)
    }

    func cleanUp() async {
        controller.reportDismissed()
        logs.close()
        for task in tasks {
            await task.value
        }
        defaults.removePersistentDomain(forName: suiteName)
    }
}
