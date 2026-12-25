import IDCChecks
import Testing
@testable import IDCPreview

@Test(arguments: PreviewScenario.allCases)
@MainActor func previewResults(_ scenario: PreviewScenario) async {
    let scan = ScanSession { check, _ in scenario.finding(for: check) }
    await scan.start().value
    let report = scan.report
    #expect(report.completedCount == Check.allCases.count)

    switch scenario {
    case .running:
        #expect(report[.processes] == .notice)
        #expect(report.passedCount == 3)
    case .missingApp:
        #expect(report[.installation] == .failed)
        #expect(report[.signature] == .skipped)
        #expect(report.passedCount == 2)
        #expect(report.summary == "Installation needs attention")
    case .unavailable:
        #expect(report[.preferences] == .unavailable)
        #expect(report[.processes] == .unavailable)
        #expect(report.passedCount == 2)
        #expect(report.summary == "Some checks couldn’t finish")
    }
}

@Test @MainActor func switchingPreviewScenariosComparesCompletedResults() async {
    let scan = ScanSession { check, _ in PreviewScenario.running.finding(for: check) }
    await scan.start().value
    await scan.restart { check, _ in PreviewScenario.missingApp.finding(for: check) }.value
    #expect(scan.changes?.count == 3)
    #expect(scan.changes?[.installation]?.status == .passed)
    #expect(scan.changes?[.signature]?.status == .passed)
    #expect(scan.changes?[.processes]?.status == .notice)

    await scan.restart { check, _ in PreviewScenario.unavailable.finding(for: check) }.value
    #expect(scan.changes?.count == 4)
    #expect(scan.changes?[.installation]?.status == .failed)
    #expect(scan.changes?[.signature]?.status == .skipped)
    #expect(scan.report[.processes] == .unavailable)
}
