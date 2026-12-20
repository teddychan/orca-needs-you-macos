import Foundation
@testable import NeedsYouCore

/// A source that returns scripted snapshots, one per check; the last one repeats.
final class FakeSource: OrcaSource, @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [SourceSnapshot]

    init(_ snapshots: [SourceSnapshot]) { queue = snapshots }

    func fetchAll() async -> SourceSnapshot {
        lock.withLock {
            queue.count > 1 ? queue.removeFirst() : queue[0]
        }
    }
}

/// A clock the test moves by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) { current = start }

    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current += seconds } }
    func set(_ date: Date) { lock.withLock { current = date } }
}

enum Fixture {
    static let studio = Mac.local(named: "Test Studio")
    static let mini = Mac(id: "env-mini", name: "Test Mini")
    static let base = Date(timeIntervalSince1970: 1_797_600_000)

    /// Hong Kong time, no daylight saving, so quiet-hours edges are exact.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        return calendar
    }()

    static func at(hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute))!
    }

    static func item(
        _ uid: String,
        number: Int = 1,
        mac: Mac = studio,
        bot: String = "Ada - Builder",
        minutesAgo: Double = 5,
        from now: Date = base
    ) -> NeedsYouItem {
        NeedsYouItem(
            uid: uid,
            number: number,
            title: "Title \(uid)",
            question: "Question \(uid)?",
            botName: bot,
            mac: mac,
            since: now.addingTimeInterval(-minutesAgo * 60),
            chatID: "chat:\(uid)"
        )
    }

    static func snapshot(_ items: [NeedsYouItem], unreachable: [Mac] = []) -> SourceSnapshot {
        var macs: [Mac] = [studio, mini]
        for mac in unreachable where !macs.contains(mac) { macs.append(mac) }
        let results = macs.map { mac in
            unreachable.contains(mac)
                ? MacResult(mac: mac, status: .unreachable)
                : MacResult(mac: mac, status: .ok(itemCount: items.filter { $0.mac == mac }.count))
        }
        return SourceSnapshot(items: items, macs: results)
    }

    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }
}

/// Answers each `orca` call with a fixture, a failure or a timeout.
final class ScriptedRunner: CommandRunner, @unchecked Sendable {
    enum Reply {
        case fixture(String)
        /// Exits 1 with this fixture as its reply, as Orca does for an error.
        case failedWith(String)
        case timeout
        case missingTool
        case fail
        /// Never answers and ignores cancellation, the worst a stuck call can do.
        case hang
    }

    private let lock = NSLock()
    private let replies: [String: Reply]
    private let fallback: Reply
    private(set) var calls: [[String]] = []
    private var stuck: [CheckedContinuation<Void, Never>] = []

    init(_ replies: [String: Reply], fallback: Reply = .fixture("items-empty")) {
        self.replies = replies
        self.fallback = fallback
    }

    func run(_ arguments: [String], timeout: Duration) async throws -> CommandResult {
        lock.withLock { calls.append(arguments) }
        // A Mac with no agents waiting unless a test says otherwise.
        let unscripted: Reply = arguments.starts(with: ["agent", "list"]) ? .fixture("agents-none") : fallback
        switch replies[arguments.joined(separator: " ")] ?? unscripted {
        case .fixture(let name):
            return CommandResult(exitCode: 0, stdout: try Fixture.data(name))
        case .failedWith(let name):
            return CommandResult(exitCode: 1, stdout: try Fixture.data(name))
        case .timeout:
            return CommandResult(exitCode: 15, stdout: Data(), timedOut: true)
        case .missingTool:
            throw CommandError.toolMissing
        case .fail:
            return CommandResult(exitCode: 1, stdout: Data("not json".utf8))
        case .hang:
            await withCheckedContinuation { continuation in
                lock.withLock { stuck.append(continuation) }
            }
            return CommandResult(exitCode: 0, stdout: Data())
        }
    }
}
