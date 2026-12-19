import Foundation
import Testing
@testable import NeedsYouCore

/// The real runner, run against real child processes started the way the app starts them
/// (no terminal, stdin closed). `/bin/sh -c <script>` stands in for Orca's tool.
@Suite("Running the tool as a child process")
struct ProcessCommandRunnerTests {
    private let runner = ProcessCommandRunner(toolPath: "/bin/sh")
    private let clock = ContinuousClock()

    private func run(_ script: String, timeout: Duration = .seconds(5)) async throws -> (CommandResult, Duration) {
        let start = clock.now
        let result = try await runner.run(["-c", script], timeout: timeout)
        return (result, clock.now - start)
    }

    @Test func aReplyIsReadWithItsExitCode() async throws {
        let (result, _) = try await run("printf '{\"ok\":true}'; exit 3")
        #expect(result.exitCode == 3)
        #expect(String(decoding: result.stdout, as: UTF8.self) == "{\"ok\":true}")
        #expect(!result.timedOut)
    }

    @Test func aLargeReplyIsReadWhole() async throws {
        let (result, _) = try await run("/usr/bin/head -c 1000000 /dev/zero")
        #expect(result.stdout.count == 1_000_000)
    }

    @Test func aCallReadingStdinGetsNothingAndEnds() async throws {
        let (result, took) = try await run("/bin/cat; echo done")
        #expect(String(decoding: result.stdout, as: UTF8.self) == "done\n")
        #expect(took < .seconds(2))
    }

    @Test func aHungCallEndsAtItsTimeout() async throws {
        let (result, took) = try await run("/bin/sleep 30", timeout: .milliseconds(300))
        #expect(result.timedOut)
        #expect(took < .seconds(2))
    }

    @Test func aCallThatIgnoresTerminateStillEndsAtItsTimeout() async throws {
        let (result, took) = try await run("trap '' TERM; /bin/sleep 30", timeout: .milliseconds(300))
        #expect(result.timedOut)
        #expect(took < .seconds(2))
    }

    @Test func aChildLeftHoldingTheOutputDoesNotHoldTheCall() async throws {
        // The tool answers and exits, but something it started keeps the output pipe open.
        let (result, took) = try await run("echo answer; /bin/sleep 30 & exit 0")
        #expect(String(decoding: result.stdout, as: UTF8.self) == "answer\n")
        #expect(!result.timedOut)
        #expect(took < .seconds(3))
    }

    @Test func aCancelledCallEndsAtOnce() async throws {
        let start = clock.now
        let task = Task { try await runner.run(["-c", "/bin/sleep 30"], timeout: .seconds(30)) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        _ = try? await task.value
        #expect(clock.now - start < .seconds(2))
    }

    /// The app runs one call per bot, four at a time per Mac, on Swift's shared threads. Every
    /// one must come back; build 7 parked a thread in `waitUntilExit` that never woke.
    @Test func manyCallsAtOnceAllComeBack() async throws {
        let start = clock.now
        let codes = await withTaskGroup(of: Int32?.self) { group in
            for index in 0..<64 {
                group.addTask {
                    try? await runner.run(["-c", "echo \(index)"], timeout: .seconds(10)).exitCode
                }
            }
            var codes: [Int32?] = []
            for await code in group { codes.append(code) }
            return codes
        }
        #expect(codes.count == 64)
        #expect(codes.allSatisfy { $0 == 0 })
        #expect(clock.now - start < .seconds(10))
    }

    @Test func noToolIsToolMissing() async {
        let missing = ProcessCommandRunner(locator: OrcaToolLocator(isExecutable: { _ in false }))
        await #expect(throws: CommandError.toolMissing) {
            try await missing.run(["--version"], timeout: .seconds(1))
        }
    }
}
