import Foundation

/// The output of one run of Orca's command-line tool.
public struct CommandResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: Data
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: Data, timedOut: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.timedOut = timedOut
    }
}

public enum CommandError: Error, Equatable {
    /// The Orca command-line tool is not on this Mac.
    case toolMissing
}

/// Runs `orca <arguments>`. The real one starts a process; tests use a scripted one.
public protocol CommandRunner: Sendable {
    func run(_ arguments: [String], timeout: Duration) async throws -> CommandResult
}

/// The real Orca source: runs Orca's command-line tool and reads its JSON. It never talks to
/// Orca's ports or files, so the tool's own sign-in and pairing rules apply.
///
/// One check: list the saved environments, then for this Mac and each environment, in
/// parallel, list its bots and each bot's Needs you items. A Mac that does not answer in time,
/// or fails part-way, counts as not reached; its partial items are dropped, so a half-read Mac
/// never shows a count lower than the truth without the warning.
///
/// A whole check ends by about twice the per-call timeout, whatever the calls do: listing the
/// other Macs, and each Mac's own reading, are each held to the timeout, so one stuck Mac only
/// costs its own warning and never holds the other Macs' items.
public struct OrcaCLISource: OrcaSource {
    private let runner: any CommandRunner
    private let localMacName: String
    private let otherMacsName: String
    private let timeout: Duration
    private let botsInParallel: Int

    public init(
        runner: any CommandRunner,
        localMacName: String,
        otherMacsName: String = "Other Macs",
        timeout: Duration = .seconds(20),
        botsInParallel: Int = 4
    ) {
        self.runner = runner
        self.localMacName = localMacName
        self.otherMacsName = otherMacsName
        self.timeout = timeout
        self.botsInParallel = max(1, botsInParallel)
    }

    public func fetchAll() async -> SourceSnapshot {
        let local = Mac.local(named: localMacName)
        // Nil when Orca could not list its saved environments: those Macs are then reported as
        // not answering, never left out as if they had nothing.
        let environments: [OrcaJSON.Environment]?
        switch await withDeadline(timeout, otherwise: Listing.failed, { await self.listEnvironments() }) {
        case .orcaMissing:
            return SourceSnapshot(items: [], macs: [MacResult(mac: local, status: .orcaMissing)])
        case .failed:
            environments = nil
        case .listed(let found):
            environments = found
        }

        let macs = [local] + (environments ?? []).map { Mac(id: $0.id, name: $0.name) }
        let perMac = await withTaskGroup(of: (Int, MacResult, [NeedsYouItem]).self) { group in
            for (index, mac) in macs.enumerated() {
                group.addTask {
                    let unreachable = (MacResult(mac: mac, status: .unreachable), [NeedsYouItem]())
                    let (result, items) = await withDeadline(self.timeout, otherwise: unreachable) {
                        await self.fetch(mac)
                    }
                    return (index, result, items)
                }
            }
            var collected: [(Int, MacResult, [NeedsYouItem])] = []
            for await entry in group { collected.append(entry) }
            return collected.sorted { $0.0 < $1.0 }
        }
        let otherMacs = environments == nil
            ? [MacResult(mac: .otherMacs(named: otherMacsName), status: .unreachable)]
            : []
        return SourceSnapshot(
            items: perMac.flatMap { $0.2 },
            macs: perMac.map { $0.1 } + otherMacs
        )
    }

    private enum Listing: Sendable {
        case listed([OrcaJSON.Environment])
        case failed
        case orcaMissing
    }

    private func listEnvironments() async -> Listing {
        do {
            let result = try await runner.run(["environment", "list", "--json"], timeout: timeout)
            guard !result.timedOut,
                  let found = try? OrcaJSON.environments(from: result.stdout) else { return .failed }
            return .listed(found)
        } catch CommandError.toolMissing {
            return .orcaMissing
        } catch {
            return .failed
        }
    }

    private func fetch(_ mac: Mac) async -> (MacResult, [NeedsYouItem]) {
        let unreachable = (MacResult(mac: mac, status: .unreachable), [NeedsYouItem]())
        let environment = mac.isLocal ? [] : ["--environment", mac.id]

        let bots: [OrcaJSON.Bot]
        do {
            let result = try await runner.run(["bot", "list", "--json"] + environment, timeout: timeout)
            guard !result.timedOut else { return unreachable }
            bots = try OrcaJSON.bots(from: result.stdout)
        } catch CommandError.toolMissing {
            return (MacResult(mac: mac, status: .orcaMissing), [])
        } catch {
            return unreachable
        }

        // Every bot counts, paused ones included.
        // At most `botsInParallel` calls at a time on one Mac.
        let fetched: [NeedsYouItem]? = await withTaskGroup(of: [NeedsYouItem]?.self) { group in
            var pending = bots.makeIterator()
            for _ in 0..<botsInParallel {
                guard let bot = pending.next() else { break }
                group.addTask { await self.fetchItems(of: bot, on: mac, environment: environment) }
            }
            var items: [NeedsYouItem] = []
            var failed = false
            while let finished = await group.next() {
                if let finished { items += finished } else { failed = true }
                if let bot = pending.next() {
                    group.addTask { await self.fetchItems(of: bot, on: mac, environment: environment) }
                }
            }
            return failed ? nil : items
        }
        guard let items = fetched else { return unreachable }
        return (MacResult(mac: mac, status: .ok(itemCount: items.count)), items)
    }

    /// Nil when the call failed, so the caller can mark the Mac not reached.
    private func fetchItems(
        of bot: OrcaJSON.Bot,
        on mac: Mac,
        environment: [String]
    ) async -> [NeedsYouItem]? {
        let arguments = ["bot", "item", "list", "--bot", bot.name, "--status", "needs-you",
                         "--limit", "100", "--json"] + environment
        guard let result = try? await runner.run(arguments, timeout: timeout),
              !result.timedOut,
              let rows = try? OrcaJSON.items(from: result.stdout) else { return nil }
        return rows
            .filter { $0.status == "needs-you" }
            .map {
                NeedsYouItem(
                    uid: $0.uid,
                    number: $0.number,
                    title: $0.title,
                    question: $0.question,
                    botName: bot.name,
                    mac: mac,
                    since: $0.since,
                    chatID: $0.chatID
                )
            }
    }
}
