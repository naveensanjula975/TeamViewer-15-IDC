import IDCChecks
import IDCUI
import SwiftUI

@main
struct IDCApp: App {
    private let diagnostics = Diagnostics()

    var body: some Scene {
        Window("TeamViewer 15 IDC", id: "diagnostics") {
            ReportView { check, report in
                await diagnostics.inspect(check, after: report)
            }
        }
        .defaultSize(width: 660, height: 590)
    }
}
