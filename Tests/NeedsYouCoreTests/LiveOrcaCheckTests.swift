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
}
