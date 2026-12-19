import Foundation

/// Runs Orca's command-line tool as a child process, with a timeout.
///
/// The tool is located on every run, so installing Orca while the app runs is picked up at the
/// next check. Orca's own session variables are left out of the child's environment: a check
/// must read the owner's Orca as the owner would, not as whichever chat started the app.
public struct ProcessCommandRunner: CommandRunner {
    private let locate: @Sendable () -> String?

    public init(locator: OrcaToolLocator = OrcaToolLocator()) {
        self.locate = { locator.locate() }
    }

    /// Runs a given program instead of Orca's tool; for tests.
    init(toolPath: String) {
        self.locate = { toolPath }
    }

    public func run(_ arguments: [String], timeout: Duration) async throws -> CommandResult {
        guard let tool = locate() else { throw CommandError.toolMissing }
        let child = ChildProcess(tool: tool, arguments: arguments)
        do {
            try child.start()
        } catch {
            throw CommandError.toolMissing
        }

        let watchdog = Task.detached {
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { child.stopForTimeout() }
        }
        // Reads until the pipe closes, off the caller's thread, so a large reply never fills
        // the pipe and stalls the child.
        let output = await Task.detached { child.readToEndAndWait() }.value
        watchdog.cancel()
        return output
    }
}

/// One run of the tool. Process and Pipe are not Sendable; this box owns them and is only
/// touched in a fixed order (start, then read and wait, with a possible terminate between).
private final class ChildProcess: @unchecked Sendable {
    private let process = Process()
    private let pipe = Pipe()
    private let lock = NSLock()
    private var timedOut = false

    init(tool: String, arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ORCA_") }
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
    }

    func start() throws {
        try process.run()
    }

    func stopForTimeout() {
        lock.withLock {
            guard process.isRunning else { return }
            timedOut = true
            process.terminate()
        }
    }

    func readToEndAndWait() -> CommandResult {
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return CommandResult(
            exitCode: process.terminationStatus,
            stdout: data,
            timedOut: lock.withLock { timedOut }
        )
    }
}
