import IDCUI
import SwiftUI

@main
struct IDCPreviewApp: App {
    private final class Selection: ObservableObject {
        @Published var scenario = PreviewScenario.running
    }

    @StateObject private var selection = Selection()

    var body: some Scene {
        let scenario = selection.scenario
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

                ReportView(isPreview: true) { check, _ in
                    try? await Task.sleep(for: .milliseconds(300))
                    return scenario.finding(for: check)
                }
                // Each scenario needs a fresh scan session with its own inspector.
                .id(scenario)
            }
        }
        .defaultSize(width: 660, height: 640)
    }
}
