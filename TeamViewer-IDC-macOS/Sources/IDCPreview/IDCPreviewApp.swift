import IDCChecks
import IDCUI
import SwiftUI

@main
struct IDCPreviewApp: App {
    @MainActor private final class Selection: ObservableObject {
        let session: ScanSession
        @Published var scenario: PreviewScenario {
            didSet {
                if scenario != oldValue { session.restart(using: scenario.inspector) }
            }
        }

        init(scenario: PreviewScenario = .running) {
            self.scenario = scenario
            session = ScanSession(inspect: scenario.inspector)
        }
    }

    @StateObject private var selection = Selection()

    var body: some Scene {
        Window("TeamViewer 15 IDC Preview", id: "preview") {
            VStack(spacing: 0) {
                Picker("Scenario", selection: $selection.scenario) {
                    ForEach(PreviewScenario.allCases, id: \.self) { sample in
                        Text(sample.rawValue).tag(sample)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                Divider()

                ReportView(previewSession: selection.session)
            }
        }
        .defaultSize(width: 660, height: 640)
    }
}
