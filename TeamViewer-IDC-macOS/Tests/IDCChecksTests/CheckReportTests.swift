import IDCChecks
import Testing

@Test func missingChecksAreSkipped() {
    let report = CheckReport([.installation: .passed])
    #expect(report[.signature] == .skipped)
    #expect(report.passedCount == 1)
}

@Test func onlySuccessfulChecksCountAsPassed() {
    let report = CheckReport([
        .installation: .passed,
        .preferences: .unavailable,
        .signature: .failed,
        .processes: .notice,
    ])
    #expect(report[.preferences] == .unavailable)
    #expect(report.passedCount == 1)
}

@Test func exportIncludesOnlyAllowlistedData() {
    var report = CheckReport()
    report.record(Finding(.passed, "/Users/Alice", "Session 123456789", metadata: .version("15.84.8")),
                  for: .installation)
    report.record(Finding(.passed, "Alice", "password", metadata: .files(user: 2, system: 1)),
                  for: .preferences)
    let text = report.plainText
    #expect(text.contains("TeamViewer 15.84.8"))
    #expect(text.contains("User files: 2   System files: 1"))
    #expect(!text.contains("Alice"))
    #expect(!text.contains("123456789"))
    #expect(!text.contains("password"))
    report.record(Finding(.failed, "bad version", "", metadata: .version("15.7\n/Users/Alice")),
                  for: .installation)
    #expect(!report.plainText.contains("Alice"))
}

@Test @MainActor func cancellationAndRetry() async {
    let session = ScanSession { _, _ in Finding(.passed, "OK", "") }
    let first = session.start()
    session.cancel()
    #expect(session.phase == .cancelled)
    #expect(session.report[.signature] == .skipped)
    let second = session.start()
    await first.value
    await second.value
    #expect(session.phase == .finished)
    #expect(session.changes == nil)
    #expect(session.report.passedCount == 4)
    #expect(session.report.summary == "All four checks passed")
}

@Test @MainActor func cancellationDiscardsLateResults() async {
    let (started, signal) = AsyncStream.makeStream(of: Bool.self)
    let session = ScanSession { check, _ in
        if check == .signature {
            signal.yield(true)
            try? await Task.sleep(for: .seconds(5))
        }
        return Finding(.passed, "OK", "")
    }
    let work = session.start()
    for await _ in started { break }
    session.cancel()
    await work.value
    #expect(session.report.passedCount == 2)
    #expect(session.report[.signature] == .skipped)
    #expect(session.phase == .cancelled)
}

@Test @MainActor func changesIncludeNewVersionsAndFileCounts() async {
    func sample(version: String, files: Int) -> ScanSession.Inspector {
        { check, _ in
            switch check {
            case .installation:
                Finding(.passed, "Full client \(version)", "", metadata: .version(version))
            case .preferences:
                Finding(.passed, "\(files) user · 0 system", "", metadata: .files(user: files, system: 0))
            default:
                Finding(.passed, "OK", "")
            }
        }
    }

    let session = ScanSession(inspect: sample(version: "15.84.8", files: 1))
    await session.start().value
    #expect(session.changes == nil)

    let update = session.restart(using: sample(version: "15.84.9", files: 2))
    #expect(session.changes == nil)
    await update.value
    #expect(session.report.passedCount == 4)
    #expect(session.changes?.count == 2)
    #expect(session.changes?[.installation]?.summary == "Full client 15.84.8")
    #expect(session.changes?[.preferences]?.summary == "1 user · 0 system")
    #expect(session.report.plainText.contains("15.84.9"))
    #expect(!session.report.plainText.contains("15.84.8"))

    await session.start().value
    #expect(session.changes?.isEmpty == true)
}

@Test @MainActor func cancelledScanPreservesLastCompletedComparison() async {
    let session = ScanSession { _, _ in Finding(.passed, "OK", "") }
    await session.start().value

    let (started, signal) = AsyncStream.makeStream(of: Bool.self)
    let partial = session.restart { check, _ in
        if check == .preferences {
            signal.yield(true)
            try? await Task.sleep(for: .seconds(5))
        }
        return Finding(.failed, "Partial scan", "")
    }
    for await _ in started { break }
    session.cancel()
    #expect(session.report[.installation] == .failed)
    #expect(session.changes == nil)

    let retry = session.restart { check, _ in
        Finding(check == .processes ? .notice : .passed, "OK", "")
    }
    await partial.value
    await retry.value
    #expect(session.changes?.count == 1)
    #expect(session.changes?[.processes]?.status == .passed)
    #expect(session.report[.processes] == .notice)
}
