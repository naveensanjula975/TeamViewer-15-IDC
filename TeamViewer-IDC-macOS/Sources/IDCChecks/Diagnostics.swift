import Foundation
import Security

// Keep synchronous filesystem and Security framework calls off the main actor.
public actor Diagnostics {
    static let bundleID = "com.teamviewer.TeamViewer"
    private let files: FileChecks
    private let verify: @Sendable (URL) -> OSStatus
    private let lookup: @Sendable () throws -> Int32

    public init() {
        self.init(
            files: FileChecks(
                app: URL(fileURLWithPath: "/Applications/TeamViewer.app", isDirectory: true),
                home: FileManager.default.homeDirectoryForCurrentUser,
                system: URL(fileURLWithPath: "/", isDirectory: true)
            ),
            verify: Self.verifyPublisher,
            lookup: Self.lookupProcesses
        )
    }

    init(files: FileChecks, verify: @escaping @Sendable (URL) -> OSStatus,
         lookup: @escaping @Sendable () throws -> Int32) {
        self.files = files
        self.verify = verify
        self.lookup = lookup
    }

    public func inspect(_ check: Check, after report: CheckReport) -> Finding {
        switch check {
        case .installation: return files.installation()
        case .preferences: return files.preferences()
        case .signature:
            guard report[.installation] == .passed else {
                return Finding(.skipped, "Requires a supported installation.",
                               "Resolve the installation issue and run the checks again.")
            }
            return signature()
        case .processes: return processes()
        }
    }

    static func verifyPublisher(_ url: URL) -> OSStatus {
        let rule = "anchor apple generic and identifier \"\(bundleID)\" and certificate leaf[subject.OU] = \"H7UGFBUGV6\""
        var requirement: SecRequirement?
        var code: SecStaticCode?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return errSecCSReqInvalid }
        let result = SecStaticCodeCreateWithPath(url as CFURL, [], &code)
        guard result == errSecSuccess, let code else {
            return result == errSecSuccess ? errSecCSInternalError : result
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement)
    }

    private func signature() -> Finding {
        switch verify(files.app) {
        case errSecSuccess:
            return Finding(.passed, "TeamViewer publisher verified",
                           "macOS verified the publisher, nested code and all architectures in this copy.")
        case errSecCSUnsigned, errSecCSReqFailed, errSecCSSignatureFailed, errSecCSResourcesInvalid,
             errSecCSSignatureInvalid, errSecCSUnsignedNestedCode, errSecCSBadObjectFormat:
            return Finding(.failed, "Publisher verification failed.",
                           "The app may be modified or damaged. Check its source or reinstall the official client.")
        default:
            return Finding(.unavailable, "macOS couldn’t verify the app.",
                           "Check that the app is readable and no update is in progress, then try again.")
        }
    }

    private static func lookupProcesses() throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-f", "^/Applications/TeamViewer[.]app/Contents/"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationReason == .exit ? process.terminationStatus : -1
    }

    private func processes() -> Finding {
        switch try? lookup() {
        case 0:
            return Finding(.notice, "TeamViewer is running.",
                           "A client or background service is active. Leave it running if you rely on remote access.")
        case 1:
            return Finding(.passed, "No matching processes found",
                           "No visible process matched the TeamViewer application path at check time.")
        default:
            return Finding(.unavailable, "Process status is unknown.",
                           "The system process lookup failed. Check Activity Monitor or try again.")
        }
    }
}
