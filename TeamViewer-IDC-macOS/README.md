# TeamViewer IDC for macOS

This SwiftUI starter project displays a sample TeamViewer 15 installation
report. The preview uses fixed data and never reads or changes TeamViewer.

## Run in VS Code

Open the folder containing `Package.swift` and install the recommended Swift
extension. Use Swift 6 or later with the macOS SDK. The deployment target is
macOS 13.

Run these commands from the integrated terminal.

```sh
swift build
swift test
swift run IDCPreview
```

## Project layout

| Path | Purpose |
| --- | --- |
| [Package.swift](Package.swift) | Swift package products and dependencies |
| [Sources/IDCChecks](Sources/IDCChecks) | Check types, results, and summary counts |
| [Sources/IDCUI](Sources/IDCUI) | Reusable SwiftUI report view |
| [Sources/IDCPreview](Sources/IDCPreview) | Development window and sample data |
| [Tests/IDCChecksTests](Tests/IDCChecksTests) | Unit tests for report behavior |

Live checks and a packaged Finder app are planned for later milestones.
