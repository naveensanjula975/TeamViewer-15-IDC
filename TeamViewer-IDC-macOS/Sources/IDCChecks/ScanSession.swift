import Combine

@MainActor
public final class ScanSession: ObservableObject {
    public typealias Inspector = @Sendable (Check, CheckReport) async -> Finding

    public enum Phase: Equatable {
        case ready
        case checking(Check)
        case cancelled
        case finished
    }

    @Published public private(set) var phase: Phase = .ready
    @Published public private(set) var report = CheckReport()

    private var inspect: Inspector
    private var task: Task<Void, Never>?
    private var previousReport: CheckReport?

    public init(inspect: @escaping Inspector) {
        self.inspect = inspect
    }

    public var isRunning: Bool {
        if case .checking = phase { return true }
        return false
    }

    /// Previous findings for changed checks, or nil until two scans have finished.
    public var changes: [Check: Finding]? {
        guard phase == .finished, let previousReport else { return nil }
        return report.changedFindings(since: previousReport)
    }

    @discardableResult
    public func restart(using inspect: @escaping Inspector) -> Task<Void, Never> {
        cancel()
        self.inspect = inspect
        return start()
    }

    @discardableResult
    public func start() -> Task<Void, Never> {
        if let task { return task }
        if phase == .finished { previousReport = report }
        report = CheckReport()
        phase = .checking(.installation)
        let work = Task { [inspect] in
            for check in Check.allCases {
                guard !Task.isCancelled else { return }
                phase = .checking(check)
                let result = await inspect(check, report)
                // A synchronous system check can finish after Cancel or a new run.
                guard !Task.isCancelled else { return }
                report.record(result, for: check)
            }
            phase = .finished
            task = nil
        }
        task = work
        return work
    }

    public func cancel() {
        guard isRunning else { return }
        task?.cancel()
        task = nil
        phase = .cancelled
    }
}
