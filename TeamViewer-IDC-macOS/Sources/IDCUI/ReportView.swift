import AppKit
import IDCChecks
import SwiftUI

public struct ReportView: View {
    @StateObject private var scan: ScanSession
    @StateObject private var presentation = Presentation()

    private final class Presentation: ObservableObject {
        @Published var sheet: Panel?
        @Published var expanded: Set<Check> = []
    }

    private let isPreview: Bool

    private enum Panel: String, Identifiable {
        case idHelp, recovery, export
        var id: String { rawValue }
    }

    public init(isPreview: Bool = false, inspect: @escaping ScanSession.Inspector) {
        self.isPreview = isPreview
        _scan = StateObject(wrappedValue: ScanSession(inspect: inspect))
    }

    public init(previewSession: ScanSession) {
        isPreview = true
        _scan = StateObject(wrappedValue: previewSession)
    }

    public var body: some View {
        let changes = scan.changes
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    summary(changedCount: changes?.count)
                    VStack(spacing: 0) {
                        ForEach(Check.allCases, id: \.self) { check in
                            if check != .installation { Divider().padding(.leading, 60) }
                            row(check, previous: changes?[check])
                        }
                    }
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
                }
                .padding(24)
            }
            Divider()
            controls
        }
        .frame(minWidth: 580, minHeight: 460)
        .onAppear {
            // SwiftPM runs an unbundled executable during development.
            if Bundle.main.bundleURL.pathExtension != "app" {
                NSApp.setActivationPolicy(.regular)
                if #available(macOS 14, *) { NSApp.activate() }
                else { NSApp.activate(ignoringOtherApps: true) }
            }
            if isPreview, scan.phase == .ready { scan.start() }
        }
        .onDisappear { scan.cancel() }
        .sheet(item: $presentation.sheet) { panel in
            switch panel {
            case .idHelp: GuideView(recovery: false)
            case .recovery: GuideView(recovery: true)
            case .export: ExportView(text: scan.report.plainText)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.blue.gradient, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("TeamViewer 15 IDC").font(.title2.bold())
                Text(isPreview ? "Preview with sample data" : "Installation diagnostics")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Label(isPreview ? "Preview" : "Read-only", systemImage: isPreview ? "eye" : "lock")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.quaternary, in: Capsule())
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }

    private func summary(changedCount: Int?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch scan.phase {
            case .ready:
                Text("Ready to check").font(.title3.bold())
                Text("Inspect the full client and local settings without changing any files.")
            case .checking(let current):
                Text("Checking \(current.rawValue.lowercased())…").font(.title3.bold())
                ProgressView(value: Double(scan.report.completedCount), total: Double(Check.allCases.count))
                    .accessibilityLabel("Checks completed")
            case .cancelled:
                Text("Check cancelled").font(.title3.bold())
                Text("Unfinished checks were skipped. Run again for a complete report.")
            case .finished:
                Text(scan.report.summary).font(.title3.bold())
                if let changedCount {
                    switch changedCount {
                    case 0: Text("No changes since the previous scan.")
                    case 1: Text("1 check changed since the previous scan.")
                    default: Text("\(changedCount) checks changed since the previous scan.")
                    }
                } else {
                    Text("Select a check for details and suggested next steps.")
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ check: Check, previous: Finding?) -> some View {
        let finding = scan.report.finding(for: check)
        let checking = scan.phase == .checking(check)
        let isOpen = presentation.expanded.contains(check)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if isOpen { presentation.expanded.remove(check) } else { presentation.expanded.insert(check) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: check.symbol)
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .frame(width: 32, height: 32)
                        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(check.rawValue).font(.headline)
                            if previous != nil {
                                Text("Changed")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.1), in: Capsule())
                            }
                        }
                        Text(finding?.summary ?? check.caption)
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let previous {
                            Text("Previously \(previous.status.rawValue) · \(previous.summary)")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    if checking {
                        ProgressView().controlSize(.small).accessibilityLabel("Checking")
                    } else if let status = finding?.status {
                        Label(status.rawValue, systemImage: status.symbol)
                            .foregroundStyle(status.color).fixedSize()
                    } else {
                        Text(scan.phase == .cancelled ? "Skipped" : "Pending")
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .opacity(finding == nil ? 0 : 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(finding == nil)
            .accessibilityValue(finding == nil ? "" : (isOpen ? "Expanded" : "Collapsed"))
            .accessibilityHint(finding == nil ? "" : (isOpen ? "Hide details" : "Show details"))
            if isOpen, let finding {
                Text(finding.detail)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.leading, 44)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button("ID Help") { presentation.sheet = .idHelp }
            Button("Recovery Guide") { presentation.sheet = .recovery }
            Spacer()
            if !isPreview {
                Button("Save Report…") { presentation.sheet = .export }
                    .disabled(scan.phase != .finished)
                    .keyboardShortcut("s")
            }
            if scan.isRunning {
                Button("Cancel") { scan.cancel() }
                    .keyboardShortcut(.cancelAction)
            } else {
                Button(scan.phase == .ready ? "Run Check" : "Run Again") {
                    presentation.expanded.removeAll()
                    scan.start()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 24).padding(.vertical, 16)
    }
}

private extension Check {
    var symbol: String {
        switch self {
        case .installation: "shippingbox"
        case .preferences: "slider.horizontal.3"
        case .signature: "checkmark.shield"
        case .processes: "waveform.path.ecg"
        }
    }

    var caption: String {
        switch self {
        case .installation: "Client version and five executables"
        case .preferences: "User and system preference files"
        case .signature: "Publisher identity and nested code"
        case .processes: "Client and background services"
        }
    }
}

private extension CheckReport.Status {
    var symbol: String {
        switch self {
        case .passed: "checkmark.circle.fill"
        case .notice: "info.circle.fill"
        case .failed: "xmark.circle.fill"
        case .unavailable: "exclamationmark.triangle.fill"
        case .skipped: "minus.circle"
        }
    }

    var color: Color {
        switch self {
        case .passed: .green
        case .notice: .blue
        case .failed: .red
        case .unavailable: .orange
        case .skipped: .secondary
        }
    }
}
