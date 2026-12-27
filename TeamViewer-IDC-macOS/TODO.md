# TeamViewer IDC for macOS — TODO

**Next step** — Open `dist/IDC.app` from Finder on the M5 and run the first
live check using a standard macOS account. See the [build instructions](README.md#build-a-local-finder-app)
if the app is missing.

## Verify the app on Apple silicon

- [ ] Confirm the window opens without Python or an administrator prompt. Check that the scan waits for **Run Check**.
- [ ] Run all four checks against a known TeamViewer 15 installation. Compare the version, preference counts, signature and process status with the expected results.
- [ ] Cancel during a scan, then choose **Run Again**. Confirm unfinished rows show **Skipped** and late results cannot overwrite the new report.
- [ ] On a Mac without TeamViewer, confirm the installation check fails, signature verification is skipped and **Recovery Guide** still opens.
- [ ] Save a report and compare it with the preview. Confirm it excludes usernames, paths, IDs, passwords and preference contents.
- [ ] Cancel the save dialog and confirm it creates no file. Try a read-only destination and verify that a retry works.
- [ ] Verify both **ID Help** links open only when selected.

## Test compatibility and accessibility

- [ ] Rebuild and rerun the tests after the process lookup and signature result changes. With only the root `TeamViewer_Service` running, confirm a standard account sees **TeamViewer is running**.
- [ ] Run **Test IDC** in VS Code and confirm `swift test` passes through Swift Package Manager.
- [ ] In `IDCPreview`, switch from **Client running** to **Installation failed** after the scan finishes. Confirm three **Changed** badges appear and **Run Again** clears them.
- [ ] Check keyboard navigation, VoiceOver announcements, light and dark appearances, and the minimum window size.
- [ ] Investigate the Intel linker warning for `libswiftCompatibilityPacks.a`. Launch the app and repeat the scan and export checks on an Intel Mac.
- [ ] Verify the minimum supported version, macOS 13. Record the macOS version, processor and outcome for each test machine.

## Before public distribution

- [ ] Set the release bundle identifier, version and build number in [Info.plist](Support/Info.plist).
- [ ] Enable Hardened Runtime, sign with Developer ID and notarize the release disk image.
- [ ] Staple the notarization ticket and test the downloaded disk image on a clean Mac.
- [ ] Document verified compatibility and known issues in the [README](README.md).

## Completed for the 0.1.0 development build

- [x] Create the SwiftUI app, sample preview and VS Code tasks.
- [x] Add failed and unavailable results to `IDCPreview` and highlight changes since the last completed scan.
- [x] Implement read-only checks for installation, preferences, publisher signature and running processes.
- [x] Add progress, cancellation, retry, expandable results, report export and help guides.
- [x] Pass all 17 [Swift tests](Tests) using the local Swift test runner.
- [x] Build `dist/IDC.app` with both `arm64` and `x86_64` and verify its local ad hoc signature.
