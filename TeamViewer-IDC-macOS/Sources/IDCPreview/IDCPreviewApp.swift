import IDCChecks
import IDCUI
import SwiftUI

@main
struct IDCPreviewApp: App {
    private let sample = CheckReport([
        .installation: .passed,
        .preferences: .passed,
        .signature: .passed,
        .processes: .notice,
    ])

    var body: some Scene {
        Window("TeamViewer 15 IDC Preview", id: "preview") {
            VStack(alignment: .leading, spacing: 16) {
                ReportView(report: sample)
                Text("Sample data only. This preview does not inspect or change your Mac.")
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(minWidth: 480)
        }
        .windowResizability(.contentSize)
    }
}
