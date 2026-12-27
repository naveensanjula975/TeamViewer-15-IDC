import Darwin
import Foundation
import Security

// Keep synchronous filesystem and Security framework calls off the main actor.
public actor Diagnostics {
    static let bundleID = "com.teamviewer.TeamViewer"
    private let files: FileChecks
    private let verify: @Sendable (URL) -> OSStatus
    private let lookup: @Sendable () throws -> Bool

    private struct ProcessListUnavailable: Error {}

    public init() {
        self.init(
            files: FileChecks(
                app: URL(fileURLWithPath: "/Applications/TeamViewer.app", isDirectory: true),
                home: FileManager.default.homeDirectoryForCurrentUser,
                system: URL(fileURLWithPath: "/", isDirectory: true)
            ),
            verify: Self.verifyPublisher,
            lookup: { try Diagnostics.hasProcess(under: "/Applications/TeamViewer.app/Contents/") }
        )
    }

    init(files: FileChecks, verify: @escaping @Sendable (URL) -> OSStatus,
         lookup: @escaping @Sendable () throws -> Bool) {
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
             errSecCSSignatureInvalid, errSecCSUnsignedNestedCode, errSecCSBadObjectFormat,
             errSecCSBadResource, errSecCSBadNestedCode, errSecCSInfoPlistFailed,
             errSecCSResourcesNotSealed, errSecCSResourcesNotFound, errSecCSResourceDirectoryFailed,
             errSecCSBadMainExecutable, errSecCSBadFrameworkVersion, errSecCSUnsealedAppRoot,
             errSecCSUnsealedFrameworkRoot, errSecCSInvalidSymlink, errSecCSInvalidAssociatedFileData,
             errSecCSSignatureUntrusted, errSecCSRevokedNotarization:
            return Finding(.failed, "Publisher verification failed.",
                           "The app may be modified or damaged. Check its source or reinstall the official client.")
        default:
            return Finding(.unavailable, "macOS couldn’t verify the app.",
                           "Check that the app is readable and no update is in progress, then try again.")
        }
    }

    /// Match executable paths. Unlike the arguments used by `pgrep -f`, macOS
    /// exposes these to standard accounts for services running as root.
    static func hasProcess(under directory: String) throws -> Bool {
        var capacity = Int(proc_listallpids(nil, 0))
        guard capacity > 0 else { throw ProcessListUnavailable() }
        var pids: [pid_t] = []
        var count = 0
        repeat {
            // Leave room for processes that start between calls. A full buffer may be truncated.
            capacity *= 2
            pids = [pid_t](repeating: 0, count: capacity)
            count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
            guard count > 0 else { throw ProcessListUnavailable() }
        } while count >= capacity

        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        var readable = false
        for pid in pids.prefix(count) where pid > 0 {
            // Processes can exit during the scan, so an individual lookup may fail.
            let length = Int(proc_pidpath(pid, &buffer, UInt32(buffer.count)))
            guard length > 0 else { continue }
            readable = true
            if String(decoding: buffer.prefix(length), as: UTF8.self).hasPrefix(directory) { return true }
        }
        guard readable else { throw ProcessListUnavailable() }
        return false
    }

    private func processes() -> Finding {
        switch try? lookup() {
        case true?:
            return Finding(.notice, "TeamViewer is running.",
                           "A client or background service is active. Leave it running if you rely on remote access.")
        case false?:
            return Finding(.passed, "No matching processes found",
                           "No visible process matched the TeamViewer application path at check time.")
        case nil:
            return Finding(.unavailable, "Process status is unknown.",
                           "The system process lookup failed. Check Activity Monitor or try again.")
        }
    }
}
