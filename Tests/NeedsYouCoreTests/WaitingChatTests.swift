import Foundation
import Testing
@testable import NeedsYouCore

/// Orca's own "needs you" count is more than items: a chat or agent that stopped to ask its
/// owner something (Orca's agent state `waiting` or `blocked`) counts too, and shows an orange
/// question mark in Orca's sidebar. The bell must list the same things, on every Mac.
@Suite("Chats waiting on the owner")
struct WaitingChatTests {
    /// Ten minutes after the newest fixture chat; the old terminal waited hours before it.
    private let now = Date(timeIntervalSince1970: 1_797_600_000)

    private func itemsCall(_ bot: String, environment: String? = nil) -> String {
        "bot item list --bot \(bot) --status needs-you --limit 100 --json"
            + (environment.map { " --environment \($0)" } ?? "")
    }

    private var replies: [String: ScriptedRunner.Reply] {
        [
            "environment list --json": .fixture("environment-list"),
            "bot list --json": .fixture("bot-list-local"),
            "bot list --json --environment env-workshop": .fixture("bot-list-remote"),
            itemsCall("Ada - Builder"): .fixture("items-empty"),
            itemsCall("Basil - Scout"): .fixture("items-empty"),
            itemsCall("Cora - Keeper", environment: "env-workshop"): .fixture("items-empty"),
            "agent list --json": .fixture("agents-none"),
            "agent list --json --environment env-workshop": .fixture("agents-workshop"),
            "worktree list --json --limit 1000 --environment env-workshop": .fixture("worktrees-workshop"),
        ]
    }

    private func fetch(_ replies: [String: ScriptedRunner.Reply]) async -> (SourceSnapshot, ScriptedRunner) {
        let runner = ScriptedRunner(replies)
        let source = OrcaCLISource(runner: runner, localMacName: "Test Studio", timeout: .seconds(1),
                                   now: { [now] in now })
        return (await source.fetchAll(), runner)
    }

    private let workshop = Mac(id: "env-workshop", name: "Workshop Mini")

    @MainActor @Test func aBotsChatWaitingOnTheOwnerRingsTheBellWithNoItemsAtAll() async {
        let (snapshot, _) = await fetch(replies)
        let state = NeedsYouStore.state(from: snapshot, checkedAt: now)
        #expect(state.bell == .ringing(count: 3))
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 0), .ok(itemCount: 3)])

        let master = state.items.first { $0.uid == "agent:session-cora-master" }
        #expect(master?.botName == "Cora - Keeper")
        #expect(master?.mac == workshop)
        #expect(master?.title == "Master Chat Jar Count")
        #expect(master?.question == "Should the cracked jars count too?")
        #expect(master?.since == Date(timeIntervalSince1970: 1_797_590_000))
        #expect(master?.worktreeID == "repo-shelves::/work/shelves/master-jars")
        #expect(master?.chatID == nil)
    }

    @Test func aBlockedChatInTheBotsHomeOpensAsTheBotsChat() async {
        let (snapshot, _) = await fetch(replies)
        let home = snapshot.items.first { $0.uid == "agent:session-cora-home" }
        #expect(home?.botName == "Cora - Keeper")
        #expect(home?.question == "May I run the label printer?")
        #expect(home?.chatID == "session-cora-home")
        #expect(home?.worktreeID == nil)
    }

    @Test func aFreshTerminalAgentCountsAndOneLeftWaitingForHoursDoesNotAsInOrca() async {
        let (snapshot, _) = await fetch(replies)
        let uids = Set(snapshot.items.map(\.uid))
        #expect(uids == ["agent:session-cora-master", "agent:session-cora-home", "agent:session-fresh-terminal"])
        // No bot owns its workspace, so the workspace's name stands where the bot's would.
        let terminal = snapshot.items.first { $0.uid == "agent:session-fresh-terminal" }
        #expect(terminal?.botName == "Tidy labels")
        #expect(terminal?.title == "Tidy the labels")
    }

    @Test func anUnreadableListOfAgentsIsAWarningNotSilence() async {
        var replies = replies
        replies["agent list --json --environment env-workshop"] = .fail
        let (snapshot, _) = await fetch(replies)
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 0), .unreachable])
        #expect(snapshot.items.isEmpty)
    }

    @Test func withoutTheWorkspaceListAWaitingChatStillShowsUnderItsWorkspaceName() async {
        var replies = replies
        replies["worktree list --json --limit 1000 --environment env-workshop"] = .fail
        let (snapshot, _) = await fetch(replies)
        #expect(snapshot.items.count == 3)
        let master = snapshot.items.first { $0.uid == "agent:session-cora-master" }
        #expect(master?.botName == "Master Chat Jar Count")
    }

    @Test func theWorkspaceListIsReadOnlyWhenAWorkspaceChatWaits() async {
        let (_, runner) = await fetch(replies)
        let worktreeCalls = runner.calls.filter { $0.first == "worktree" }
        #expect(worktreeCalls.map { $0.last } == ["env-workshop"])
    }

    @Test func aWorkspaceChatOpensItsWorkspaceOnItsOwnMac() {
        let item = NeedsYouItem(uid: "agent:s", number: 0, title: "T", question: nil, botName: "Cora - Keeper",
                                mac: workshop, since: now, chatID: nil, worktreeID: "repo::/w/x")
        #expect(OpenPlan.plan(for: item).arguments ==
            ["worktree", "activate", "--worktree", "id:repo::/w/x", "--json", "--environment", "env-workshop"])
    }

    @Test func openingAWorkspaceChatSaysWhereItOpened() async {
        let remote = NeedsYouItem(uid: "agent:s", number: 0, title: "T", question: nil, botName: "Cora - Keeper",
                                  mac: workshop, since: now, chatID: nil, worktreeID: "repo::/w/x")
        let local = NeedsYouItem(uid: "agent:s", number: 0, title: "T", question: nil, botName: "Ada - Builder",
                                 mac: .local(named: "Test Studio"), since: now, chatID: nil, worktreeID: "repo::/w/x")
        let runner = ScriptedRunner([
            "worktree activate --worktree id:repo::/w/x --json --environment env-workshop": .fixture("worktree-activate"),
            "worktree activate --worktree id:repo::/w/x --json": .fixture("worktree-activate"),
        ], fallback: .fail)
        let opener = ItemOpener(runner: runner, timeout: .seconds(1))
        #expect(await opener.open(remote) == .openedOnItsMac(workshop))
        #expect(await opener.open(local) == .shown)
        let failing = ItemOpener(runner: ScriptedRunner([:], fallback: .failedWith("error")), timeout: .seconds(1))
        #expect(await failing.open(local) == .failed(.orca(message: "No bot named Nobody.")))
    }
}
