import Foundation

public enum Check: String, CaseIterable, Sendable {
    case installation = "Installation"
    case preferences = "Preferences"
    case signature = "Publisher signature"
    case processes = "Running processes"
}

public struct Finding: Equatable, Sendable {
    public enum Metadata: Equatable, Sendable {
        case version(String)
        case files(user: Int, system: Int)
    }

    public let status: CheckReport.Status
    public let summary: String
    public let detail: String
    let metadata: Metadata?

    public init(_ status: CheckReport.Status, _ summary: String, _ detail: String,
                metadata: Metadata? = nil) {
        self.status = status
        self.summary = summary
        self.detail = detail
        self.metadata = metadata
    }
}

public struct CheckReport: Sendable {
    public enum Status: String, Sendable {
        case passed = "Passed"
        case notice = "Notice"
        case failed = "Failed"
        case unavailable = "Unavailable"
        case skipped = "Skipped"
    }

    private var results: [Check: Finding]

    public init(_ statuses: [Check: Status] = [:]) {
        results = statuses.mapValues { Finding($0, $0.rawValue, "") }
    }

    public mutating func record(_ finding: Finding, for check: Check) {
        results[check] = finding
    }

    public func finding(for check: Check) -> Finding? { results[check] }

    func changedFindings(since previous: CheckReport) -> [Check: Finding] {
        previous.results.filter { check, old in results[check] != old }
    }

    public subscript(_ check: Check) -> Status {
        results[check]?.status ?? .skipped
    }

    public var completedCount: Int { results.count }

    public var passedCount: Int {
        results.values.filter { $0.status == .passed }.count
    }

    public var summary: String {
        if passedCount == Check.allCases.count { return "All four checks passed" }
        if let problem = Check.allCases.first(where: { self[$0] == .failed }) {
            return "\(problem.rawValue) needs attention"
        }
        if Check.allCases.contains(where: { [.unavailable, .skipped].contains(self[$0]) }) {
            return "Some checks couldn’t finish"
        }
        return "\(passedCount) of \(Check.allCases.count) checks passed"
    }

    // Only structured, validated values can enter an export. UI details stay on screen.
    public var plainText: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var lines = [
            "TeamViewer 15 IDC — Installation report",
            "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            "",
        ]
        for check in Check.allCases {
            lines.append("\(check.rawValue): \(self[check].rawValue)")
            switch (check, results[check]?.metadata) {
            case let (.installation, .version(version)) where Self.supports(version):
                lines.append("  TeamViewer \(version)")
            case let (.preferences, .files(user, system)):
                lines.append("  User files: \(user)   System files: \(system)")
            default:
                break
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func supports(_ version: String) -> Bool {
        version.wholeMatch(of: /15(?:\.[0-9]+)+/) != nil
    }
}
