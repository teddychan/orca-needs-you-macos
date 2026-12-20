import Foundation
import Testing
@testable import NeedsYouCore

/// One real check against the Orca on this Mac, run the way the app runs it from Finder: the
/// real source and runner, the tool found the app's way, no shell PATH, no Orca session
/// variables, stdin closed. It reads only, and prints counts only, never item text.
///
/// Off by default, because it needs Orca: `NEEDS_YOU_LIVE_CHECK=1 swift test --filter Live`.
@Suite("A live check against this Mac's Orca")
struct LiveOrcaCheckTests {
    static let enabled = ProcessInfo.processInfo.environment["NEEDS_YOU_LIVE_CHECK"] == "1"

    @Test(.enabled(if: enabled)) func aFinderLaunchedCheckFinishesWithinTheTimeout() async {
        let home = NSHomeDirectory()
        let user = NSUserName()
        let finderEnvironment = [
            "HOME": home,
            "USER": user,
            "LOGNAME": user,
            "SHELL": "/bin/zsh",
            "TMPDIR": NSTemporaryDirectory(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        let locator = OrcaToolLocator()
        let runner = ProcessCommandRunner(locate: { locator.locate() }, environment: finderEnvironment)
        let source = OrcaCLISource(runner: runner, localMacName: "This Mac")

        let clock = ContinuousClock()
        let start = clock.now
        let snapshot = await source.fetchAll()
        let took = clock.now - start

        let macs = snapshot.macs.map { "\($0.mac.isLocal ? "this Mac" : "other Mac"): \($0.status)" }
        print("live check: \(snapshot.items.count) Needs you items in \(took); \(macs.joined(separator: "; "))")
        #expect(took < .seconds(45))
        #expect(snapshot.macs.allSatisfy { $0.status != .orcaMissing })
        #expect(snapshot.macs.first?.status != .unreachable)
    }

    /// Opens the first Needs you item with a chat on this Mac and on another Mac, the way the
    /// app does from Finder, and checks what a person would see. It switches Orca's tab to
    /// those chats, so it has its own switch: `NEEDS_YOU_LIVE_OPEN=1 swift test --filter Live`.
    static let openEnabled = ProcessInfo.processInfo.environment["NEEDS_YOU_LIVE_OPEN"] == "1"

    @Test(.enabled(if: openEnabled)) func openInOrcaShowsALocalChatAndSaysWhereAnotherMacsChatOpened() async {
        let user = NSUserName()
        let finderEnvironment = [
            "HOME": NSHomeDirectory(), "USER": user, "LOGNAME": user, "SHELL": "/bin/zsh",
            "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        let locator = OrcaToolLocator()
        let runner = ProcessCommandRunner(locate: { locator.locate() }, environment: finderEnvironment)
        let snapshot = await OrcaCLISource(runner: runner, localMacName: "This Mac").fetchAll()
        let opener = ItemOpener(runner: runner)

        let local = snapshot.items.first { $0.mac.isLocal && $0.chatID != nil }
        let remote = snapshot.items.first { !$0.mac.isLocal && $0.chatID != nil }
        if let local {
            let outcome = await opener.open(local)
            print("live open, this Mac: \(outcome)")
            #expect(outcome == .shown)
        } else {
            print("live open, this Mac: no Needs you item with a chat to open")
        }
        if let remote {
            let outcome = await opener.open(remote)
            print("live open, other Mac: \(outcome == .openedOnItsMac(remote.mac) ? "opened on its own Mac" : "\(outcome)")")
            #expect(outcome == .openedOnItsMac(remote.mac))
        } else {
            print("live open, other Mac: no Needs you item with a chat to open")
        }
    }
}

/// Runs the real source over Orca replies recorded earlier, to see what the app would have
/// shown at that moment. Off by default: `NEEDS_YOU_REPLAY_DIR=<folder> swift test --filter Replay`.
/// The folder holds one file per call, named by its arguments joined with `_` plus `.json`
/// (for example `agent_list_--json_--environment_<id>.json`); a call with no file fails.
@Suite("A check replayed from recorded Orca replies")
struct ReplayedOrcaCheckTests {
    static let folder = ProcessInfo.processInfo.environment["NEEDS_YOU_REPLAY_DIR"]

    struct FolderRunner: CommandRunner {
        let folder: URL
        func run(_ arguments: [String], timeout: Duration) async throws -> CommandResult {
            let file = folder.appendingPathComponent(arguments.joined(separator: "_") + ".json")
            guard let data = try? Data(contentsOf: file) else {
                return CommandResult(exitCode: 1, stdout: Data("not recorded".utf8))
            }
            return CommandResult(exitCode: 0, stdout: data)
        }
    }

    @Test(.enabled(if: folder != nil)) func printWhatTheBellWouldList() async {
        let runner = FolderRunner(folder: URL(fileURLWithPath: Self.folder ?? ""))
        let snapshot = await OrcaCLISource(runner: runner, localMacName: "This Mac").fetchAll()
        for result in snapshot.macs { print("replay mac: \(result.mac.name): \(result.status)") }
        for item in snapshot.items {
            let open = OpenPlan.plan(for: item).arguments?.joined(separator: " ") ?? "none"
            print("replay item: \(item.botName) · \(item.mac.name) · \(item.title) · open: \(open)")
        }
        #expect(snapshot.macs.allSatisfy { $0.status != .unreachable })
    }
}
