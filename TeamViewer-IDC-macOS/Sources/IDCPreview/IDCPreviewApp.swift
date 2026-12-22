import IDCChecks
import IDCUI
import SwiftUI

@main
struct IDCPreviewApp: App {
    var body: some Scene {
        Window("TeamViewer 15 IDC Preview", id: "preview") {
            ReportView(isPreview: true) { check, _ in
                try? await Task.sleep(for: .milliseconds(300))
                switch check {
                case .installation:
                    return Finding(.passed, "Full client 15.84.8", "Five executables found.")
                case .preferences:
                    return Finding(.passed, "1 user · 0 system", "One matching user preference file.")
                case .signature:
                    return Finding(.passed, "TeamViewer publisher verified", "Both architectures passed.")
                case .processes:
                    return Finding(.notice, "TeamViewer is running.", "A background service is active.")
                }
            }
        }
        .defaultSize(width: 660, height: 590)
    }
}
