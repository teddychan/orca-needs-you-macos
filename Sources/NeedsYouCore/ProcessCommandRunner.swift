import Darwin
import Foundation

/// Runs Orca's command-line tool as a child process, with a timeout.
///
/// The tool is located on every run, so installing Orca while the app runs is picked up at the
/// next check. Orca's own session variables are left out of the child's environment: a check
/// must read the owner's Orca as the owner would, not as whichever chat started the app.
///
/// Nothing here blocks a thread. The reply is read as it arrives and the exit comes from the
/// process's termination handler; `waitUntilExit` and `readToEnd` are never called, because
/// both park a thread until something else happens, and build 7 left a check waiting in
/// `waitUntilExit` for good after its child had already exited. A call always comes back by its
/// timeout or when its task is cancelled, whatever the child or anything it started does.
public struct ProcessCommandRunner: CommandRunner {
    private let locate: @Sendable () -> String?
    private let environment: [String: String]

    public init(locator: OrcaToolLocator = OrcaToolLocator()) {
        self.init(locate: { locator.locate() }, environment: ProcessInfo.processInfo.environment)
    }

    /// Runs a given program, or Orca's tool, with a given environment; for tests, which also use
    /// it to start the tool the way Finder starts the app (no shell PATH, no Orca variables).
    init(
        locate: @escaping @Sendable () -> String?,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.locate = locate
        self.environment = environment.filter { !$0.key.hasPrefix("ORCA_") }
    }

    init(toolPath: String) {
        self.init(locate: { toolPath })
    }

    public func run(_ arguments: [String], timeout: Duration) async throws -> CommandResult {
        guard let tool = locate() else { throw CommandError.toolMissing }
        let child = ChildProcess(tool: tool, arguments: arguments, environment: environment)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                child.start(timeout: timeout) { continuation.resume(with: $0) }
            }
        } onCancel: {
            child.stop(timedOut: false)
        }
    }
}

/// One run of the tool. Process and Pipe are not Sendable; this box owns them, and every
/// change of state happens under its lock. It finishes exactly once: when the child has exited
/// and its output has closed, shortly after the exit if something the child started still holds
/// the output open, or at the timeout or a cancel.
private final class ChildProcess: @unchecked Sendable {
    /// How long to wait for the output to close once the child has exited.
    private static let drainGrace: DispatchTimeInterval = .milliseconds(500)
    /// How long a child gets to end after SIGTERM before SIGKILL.
    private static let killGrace: DispatchTimeInterval = .seconds(2)

    private let process = Process()
    private let pipe = Pipe()
    private let lock = NSLock()
    private var output = Data()
    private var exited = false
    private var outputClosed = false
    private var finished = false
    private var completion: ((Result<CommandResult, Error>) -> Void)?

    init(tool: String, arguments: [String], environment: [String: String]) {
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
    }

    func start(timeout: Duration, completion: @escaping (Result<CommandResult, Error>) -> Void) {
        // Cancelled before it started: end at once, and start nothing.
        let alreadyStopped: Bool = lock.withLock {
            if finished { return true }
            self.completion = completion
            return false
        }
        if alreadyStopped {
            completion(.failure(CancellationError()))
            return
        }

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            self?.received(chunk)
        }
        process.terminationHandler = { [weak self] _ in self?.childExited() }

        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            finish(.failure(CommandError.toolMissing))
            return
        }
        // Our copy of the write end must close, or the read end never sees the end of the reply.
        try? pipe.fileHandleForWriting.close()

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout.dispatchInterval) { [weak self] in
            self?.stop(timedOut: true)
        }
    }

    /// Ends the call now: at the timeout, or because its task was cancelled. The child is asked
    /// to stop, and killed if it has not stopped shortly after.
    func stop(timedOut: Bool) {
        let running = lock.withLock { !finished && process.isRunning }
        if running {
            process.terminate()
            let pid = process.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.killGrace) { [weak self] in
                guard let self, lock.withLock({ !exited }) else { return }
                kill(pid, SIGKILL)
            }
        }
        if timedOut {
            // A child that already exited and is only draining its output did not time out.
            let hasExited = lock.withLock { exited }
            finish(.success(result(timedOut: !hasExited)))
        } else {
            finish(.failure(CancellationError()))
        }
    }

    private func received(_ chunk: Data) {
        let done: Bool = lock.withLock {
            if chunk.isEmpty {
                outputClosed = true
            } else {
                output.append(chunk)
            }
            return outputClosed && exited
        }
        if done { finish(.success(result(timedOut: false))) }
    }

    private func childExited() {
        let done: Bool = lock.withLock {
            exited = true
            return outputClosed
        }
        if done {
            finish(.success(result(timedOut: false)))
            return
        }
        // Something the child started may still hold the output open; do not wait for it.
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.drainGrace) { [weak self] in
            guard let self else { return }
            finish(.success(result(timedOut: false)))
        }
    }

    private func result(timedOut: Bool) -> CommandResult {
        lock.withLock {
            CommandResult(
                exitCode: exited ? process.terminationStatus : -1,
                stdout: output,
                timedOut: timedOut
            )
        }
    }

    private func finish(_ outcome: Result<CommandResult, Error>) {
        let deliver: ((Result<CommandResult, Error>) -> Void)? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            defer { completion = nil }
            return completion
        }
        guard let deliver else { return }
        pipe.fileHandleForReading.readabilityHandler = nil
        try? pipe.fileHandleForReading.close()
        deliver(outcome)
    }
}

private extension Duration {
    var dispatchInterval: DispatchTimeInterval {
        let (seconds, attoseconds) = components
        let nanoseconds = seconds * 1_000_000_000 + attoseconds / 1_000_000_000
        return .nanoseconds(Int(clamping: max(0, nanoseconds)))
    }
}
