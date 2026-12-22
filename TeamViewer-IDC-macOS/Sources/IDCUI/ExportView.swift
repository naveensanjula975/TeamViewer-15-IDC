import SwiftUI
import UniformTypeIdentifiers

struct ExportView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @StateObject private var panel = SavePanel()

    private final class SavePanel: ObservableObject {
        @Published var saving = false
        @Published var failed = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save Report").font(.title2.bold())
            Text("Only the text below will be saved. No paths, IDs or preference contents are included.")
                .fixedSize(horizontal: false, vertical: true)
            Text(text)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save…") { panel.saving = true }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
        .fileExporter(isPresented: $panel.saving, document: TextReport(text: text),
                      contentType: .plainText, defaultFilename: "IDC-report.txt") { result in
            switch result {
            case .success: dismiss()
            case .failure(let error):
                panel.failed = (error as? CocoaError)?.code != .userCancelled
            }
        }
        .alert("Couldn’t save the report", isPresented: $panel.failed) {
            Button("OK") { }
        } message: {
            Text("Choose a writable folder and try again.")
        }
    }
}

private struct TextReport: FileDocument {
    static let readableContentTypes = [UTType.plainText]
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
