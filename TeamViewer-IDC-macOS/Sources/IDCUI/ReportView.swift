import IDCChecks
import SwiftUI

public struct ReportView: View {
    private let report: CheckReport

    public init(report: CheckReport) {
        self.report = report
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("TeamViewer 15 IDC", systemImage: "arrow.left.arrow.right")
                .font(.title.bold())

            GroupBox {
                VStack(spacing: 12) {
                    ForEach(Check.allCases, id: \.self) { check in
                        if check != Check.allCases.first {
                            Divider()
                        }
                        LabeledContent(check.rawValue) {
                            statusLabel(report[check])
                        }
                    }
                }
                .padding(10)
            } label: {
                Text("\(report.passedCount) of \(Check.allCases.count) checks passed")
                    .font(.headline)
                    .padding(.bottom, 4)
            }
        }
    }

    @ViewBuilder
    private func statusLabel(_ status: CheckReport.Status) -> some View {
        switch status {
        case .passed:
            Label(status.rawValue, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .notice:
            Label(status.rawValue, systemImage: "info.circle.fill").foregroundStyle(.blue)
        case .failed:
            Label(status.rawValue, systemImage: "xmark.circle.fill").foregroundStyle(.red)
        case .unavailable, .skipped:
            Label(status.rawValue, systemImage: "minus.circle").foregroundStyle(.secondary)
        }
    }
}
