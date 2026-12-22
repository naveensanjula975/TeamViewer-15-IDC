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
