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
