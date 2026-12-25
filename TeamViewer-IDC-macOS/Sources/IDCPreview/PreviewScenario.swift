import IDCChecks

enum PreviewScenario: String, CaseIterable, Sendable {
    case running = "Client running"
    case missingApp = "Installation failed"
    case unavailable = "Checks unavailable"

    var inspector: ScanSession.Inspector {
        { check, _ in
            try? await Task.sleep(for: .milliseconds(300))
            return finding(for: check)
        }
    }

    func finding(for check: Check) -> Finding {
        switch (self, check) {
        case (.missingApp, .installation):
            Finding(.failed, "Missing TeamViewer.app",
                    "Check that the TeamViewer 15 full client is installed in Applications.")
        case (.missingApp, .signature):
            Finding(.skipped, "Requires a supported installation.",
                    "Install the full client and run the checks again.")
        case (.missingApp, .processes):
            Finding(.passed, "No matching processes found",
                    "No visible process matched the TeamViewer application path.")
        case (.unavailable, .preferences):
            Finding(.unavailable, "Couldn’t inspect system preferences.",
                    "Check directory access with your administrator, then try again.")
        case (.unavailable, .processes):
            Finding(.unavailable, "Process status is unknown.",
                    "The system process lookup failed. Check Activity Monitor or try again.")
        case (_, .installation):
            Finding(.passed, "Full client 15.84.8", "Five executables found.")
        case (_, .preferences):
            Finding(.passed, "1 user · 0 system", "One matching user preference file.")
        case (_, .signature):
            Finding(.passed, "TeamViewer publisher verified", "Both architectures passed.")
        case (.running, .processes):
            Finding(.notice, "TeamViewer is running.", "A background service is active.")
        }
    }
}
