public enum Check: String, CaseIterable, Sendable {
    case installation = "Installation"
    case preferences = "Preferences"
    case signature = "Publisher signature"
    case processes = "Running processes"
}

public struct CheckReport: Sendable {
    public enum Status: String, Sendable {
        case passed = "Passed"
        case notice = "Notice"
        case failed = "Failed"
        case unavailable = "Unavailable"
        case skipped = "Skipped"
    }

    private let results: [Check: Status]

    public init(_ results: [Check: Status]) {
        self.results = results
    }

    public subscript(_ check: Check) -> Status {
        results[check] ?? .skipped
    }

    public var passedCount: Int {
        results.values.filter { $0 == .passed }.count
    }
}
