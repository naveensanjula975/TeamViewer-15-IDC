# TeamViewer IDC for macOS

A SwiftUI utility that checks the TeamViewer 15 full client from a standard
macOS account. **Run Check** starts a read-only scan. The app never edits
TeamViewer, changes its ID, stops processes, or requests administrator access.

## Run in VS Code

Open this folder in VS Code and install the recommended Swift extension.
Use Swift 6 or later with the macOS SDK. The app targets macOS 13 and later.

Select **Terminal → Run Task → Run IDC** or use the integrated terminal.

```sh
swift run IDC
```

**Run sample preview** opens a separate window with simulated results.
Use **Scenario** to switch between **Client running**, **Installation failed**
(missing app, signature check skipped), and **Checks unavailable** (unreadable
preferences and unknown process status). Each selection starts a fresh sample
scan without accessing TeamViewer. Let **Client running** finish, then select
**Installation failed** to see three changed checks. Choose **Run Again** with
the same scenario to see the highlights clear.

To try the preview and run the tests from the terminal, use these commands.

```sh
swift run IDCPreview
swift test
```

## Build a local Finder app

Press **⇧⌘B** in VS Code or run the following commands in this folder.

```sh
./Scripts/build-app.sh
open dist/IDC.app
```

The script uses the Apple command-line tools to compile both Apple silicon
and Intel versions. It combines them into one app and verifies a local ad hoc
signature. The build is for local development. Public distribution still
requires a separate signing and notarization workflow.

## Read the results

Select a row for details. **Cancel** skips unfinished checks. A system check
already in progress may finish in the background. Its late result is discarded.

After **Run Again**, the summary counts changes since the previous completed
scan. Each **Changed** row shows the previous status and summary below the
current result. A different client version or file count can trigger a
highlight even when the check still passes.

The app keeps the comparison in memory for the current session. Cancelling a
scan preserves the last completed results for the next comparison. Saved
reports contain only the current results.

| Check | What it examines |
| --- | --- |
| Installation | The bundle identifier, version and five expected executables in `/Applications/TeamViewer.app` |
| Preferences | Matching user and system file counts, ownership, and file types. The app never reads preference contents. |
| Publisher signature | The expected TeamViewer signing identity, all architectures, and nested code. This check is skipped if installation validation fails. |
| Running processes | The client and background services running from the expected app path |

**Save Report** previews the exact text before opening the save dialog.
Only macOS and supported client versions, check statuses, and file counts
are exported. **ID Help** opens official support links on request.
**Recovery Guide** explains how to interpret backups from the legacy CLI.

## Project layout

| Path | Purpose |
| --- | --- |
| [Sources/IDC](Sources/IDC) | Live app entry point |
| [Sources/IDCChecks](Sources/IDCChecks) | Read-only checks, scan lifecycle, report formatting |
| [Sources/IDCUI](Sources/IDCUI) | SwiftUI dashboard, guides, and report export |
| [Sources/IDCPreview](Sources/IDCPreview) | Sample data for development |
| [Tests/IDCChecksTests](Tests/IDCChecksTests) | Temporary fixtures and unit tests |
| [Tests/IDCPreviewTests](Tests/IDCPreviewTests) | Sample results and summaries |
| [Scripts/build-app.sh](Scripts/build-app.sh) | Local universal app build |
