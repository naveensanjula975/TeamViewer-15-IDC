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

    private let inspect: Inspector
    private var task: Task<Void, Never>?

    public init(inspect: @escaping Inspector) {
        self.inspect = inspect
    }

    public var isRunning: Bool {
        if case .checking = phase { return true }
        return false
    }

    @discardableResult
    public func start() -> Task<Void, Never> {
        if let task { return task }
        report = CheckReport()
        phase = .checking(.installation)
        let work = Task {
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
