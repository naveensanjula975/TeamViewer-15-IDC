import Foundation
import Security
import Testing
@testable import IDCChecks

// Use temporary files, with no dependency on the installed client or the user's settings.
private struct Fixture {
    let root: URL
    let files: FileChecks
    var contents: URL { files.app.appendingPathComponent("Contents") }
    var preferences: URL { files.home.appendingPathComponent("Library/Preferences") }
    var metadata: URL { contents.appendingPathComponent("Info.plist") }

    init() throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString)
        files = FileChecks(app: root.appendingPathComponent("TeamViewer.app"),
                           home: root.appendingPathComponent("User Home"),
                           system: root.appendingPathComponent("System"))
        try FileManager.default.createDirectory(at: preferences, withIntermediateDirectories: true)
        for name in FileChecks.executables {
            let url = contents.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data([1]).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        try writeInfo()
    }

    func writeInfo(version: String = "15.84.8", id: String = Diagnostics.bundleID) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": id,
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": "TeamViewer",
        ], format: .xml, options: 0)
        try data.write(to: metadata)
    }

    func cleanUp() throws { try FileManager.default.removeItem(at: root) }
}

@Test func validInstallationAndPreferencesRemainUnchanged() throws {
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    let data = Data("private settings".utf8)
    for name in ["com.TeamViewer.TeamViewer.plist", "COM.TEAMVIEWER.TEAMVIEWER.PREFERENCES.PLIST",
                 "com.teamviewer.host.plist", "com.teamviewer.TeamViewer.plist.bak"] {
        try data.write(to: fixture.preferences.appendingPathComponent(name))
    }
    let info = try Data(contentsOf: fixture.metadata)
    let installation = fixture.files.installation()
    let preferences = fixture.files.preferences()
    #expect(installation.status == .passed)
    #expect(installation.summary.contains("15.84.8"))
    #expect(preferences.status == .passed)
    #expect(preferences.summary == "2 user · 0 system")
    #expect(try Data(contentsOf: fixture.metadata) == info)
    #expect(!FileManager.default.fileExists(atPath: fixture.files.system.path))
    let names = try FileManager.default.contentsOfDirectory(atPath: fixture.preferences.path)
    #expect(names.count == 4)
    for name in names {
        let current = try Data(contentsOf: fixture.preferences.appendingPathComponent(name))
        #expect(current == data)
    }
}

@Test func rejectsUnexpectedBundleMetadata() throws {
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    for version in ["16.0", "15", "15.1beta", "15.3\n", "15.x"] {
        try fixture.writeInfo(version: version)
        #expect(fixture.files.installation().status == .failed)
    }
    try fixture.writeInfo(id: "com.example.other")
    #expect(fixture.files.installation().status == .failed)
    try Data("bad plist".utf8).write(to: fixture.metadata)
    #expect(fixture.files.installation().status == .failed)
}

@Test func missingOrLinkedExecutableSkipsPublisherCheck() async throws {
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    let helper = fixture.contents.appendingPathComponent("Helpers/Restarter")
    try FileManager.default.removeItem(at: helper)
    #expect(fixture.files.installation().summary.contains("Restarter"))
    try FileManager.default.createSymbolicLink(at: helper, withDestinationURL: fixture.metadata)
    #expect(fixture.files.installation().status == .failed)
    let diagnostics = Diagnostics(files: fixture.files, verify: { _ in
        Issue.record("Verification must wait for a valid installation.")
        return errSecSuccess
    }, lookup: { false })
    let result = await diagnostics.inspect(.signature, after: CheckReport([.installation: .failed]))
    #expect(result.status == .skipped)
}

@Test func rejectsLinkedPreferencesAndDirectories() throws {
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    let path = fixture.preferences.appendingPathComponent("com.teamviewer.TeamViewer.plist")
    let manager = FileManager.default
    try manager.createSymbolicLink(at: path, withDestinationURL: fixture.metadata)
    #expect(fixture.files.preferences().status == .failed)
    try manager.removeItem(at: path)
    try manager.linkItem(at: fixture.metadata, to: path)
    #expect(fixture.files.preferences().status == .failed)
    try manager.removeItem(at: fixture.preferences)
    #expect(fixture.files.preferences().status == .passed)
    try manager.createSymbolicLink(at: fixture.preferences, withDestinationURL: fixture.contents)
    #expect(fixture.files.preferences().status == .failed)
}

@Test func publisherAndProcessResults() async throws {
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    let report = CheckReport([.installation: .passed])
    // A nil process result represents a failed lookup.
    let cases: [(OSStatus, Bool?, CheckReport.Status, CheckReport.Status)] = [
        (errSecSuccess, false, .passed, .passed),
        (errSecCSReqFailed, true, .failed, .notice),
        (errSecCSUnsigned, nil, .failed, .unavailable),
        (errSecCSBadResource, false, .failed, .passed),
        (errSecCSBadNestedCode, false, .failed, .passed),
        (errSecCSInfoPlistFailed, false, .failed, .passed),
        (errSecCSSignatureNotVerifiable, false, .unavailable, .passed),
        (errSecCSInternalError, nil, .unavailable, .unavailable),
    ]
    for (signature, running, first, second) in cases {
        let diagnostics = Diagnostics(files: fixture.files, verify: { _ in signature }, lookup: {
            guard let running else { throw CocoaError(.fileReadUnknown) }
            return running
        })
        let publisher = await diagnostics.inspect(.signature, after: report)
        let processes = await diagnostics.inspect(.processes, after: report)
        #expect(publisher.status == first)
        #expect(processes.status == second)
    }
    let native = Diagnostics.verifyPublisher(fixture.files.app)
    #expect(native != errSecSuccess)
    #expect(native != errSecCSReqInvalid)
}

@Test func processLookupIncludesRootServices() throws {
    // launchd always runs as root from /sbin, even when the tests use a standard account.
    #expect(try Diagnostics.hasProcess(under: "/sbin/launchd"))
    #expect(try !Diagnostics.hasProcess(under: "/\(UUID().uuidString)/"))
}

@Test func inaccessiblePreferencesAreNotReportedAsEmpty() throws {
    guard getuid() != 0 else { return }
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    let manager = FileManager.default
    try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: fixture.preferences.path)
    defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.preferences.path) }
    #expect(fixture.files.preferences().status == .unavailable)
}

@Test @MainActor func missingAppStillChecksPreferencesAndProcesses() async throws {
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    try FileManager.default.removeItem(at: fixture.files.app)
    let diagnostics = Diagnostics(files: fixture.files, verify: { _ in
        Issue.record("A missing app has no signature to inspect.")
        return errSecSuccess
    }, lookup: { throw CocoaError(.fileNoSuchFile) })
    let scan = ScanSession { check, report in
        await diagnostics.inspect(check, after: report)
    }
    await scan.start().value
    #expect(scan.phase == .finished)
    #expect(scan.report[.installation] == .failed)
    #expect(scan.report[.preferences] == .passed)
    #expect(scan.report[.signature] == .skipped)
    #expect(scan.report[.processes] == .unavailable)
    #expect(scan.report.summary == "Installation needs attention")
    #expect(!scan.report.plainText.contains(fixture.root.path))
}

@Test func nonExecutableAndEmptyHelpersFail() throws {
    let fixture = try Fixture()
    defer { try? fixture.cleanUp() }
    let helper = fixture.contents.appendingPathComponent("Helpers/Restarter")
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: helper.path)
    #expect(fixture.files.installation().status == .failed)
    try Data().write(to: helper)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
    #expect(fixture.files.installation().status == .failed)
}
