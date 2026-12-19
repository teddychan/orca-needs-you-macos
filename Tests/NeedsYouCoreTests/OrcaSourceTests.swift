import Foundation
import Testing
@testable import NeedsYouCore

@Suite("Reading Orca's JSON")
struct OrcaJSONTests {
    @Test func botsLocalToTheAnsweringOrcaOnlyPausedIncluded() throws {
        let bots = try OrcaJSON.bots(from: Fixture.data("bot-list-local"))
        #expect(bots.map(\.name) == ["Ada - Builder", "Basil - Scout"])
        #expect(bots.map(\.paused) == [false, true])
    }

    @Test func environments() throws {
        let environments = try OrcaJSON.environments(from: Fixture.data("environment-list"))
        #expect(environments == [OrcaJSON.Environment(id: "env-workshop", name: "Workshop Mini")])
        #expect(try OrcaJSON.environments(from: Fixture.data("environment-list-empty")).isEmpty)
    }

    @Test func normalItems() throws {
        let items = try OrcaJSON.items(from: Fixture.data("items-ada"))
        #expect(items.map(\.uid) == ["item-ada-12", "item-ada-15"])
        #expect(items[0].number == 12)
        #expect(items[0].title == "Paint the garden shed")
        #expect(items[0].question == "Blue or green for the door?")
        #expect(items[0].status == "needs-you")
        #expect(items[0].since == Date(timeIntervalSince1970: 1_797_590_000))
        #expect(items[0].chatID == "chat:session-ada-1")
    }

    @Test func aQuestionGivenAsAnObjectOrAList() throws {
        #expect(try OrcaJSON.items(from: Fixture.data("items-ada"))[1].question == "Order the large packet?")
        #expect(try OrcaJSON.items(from: Fixture.data("items-basil-paused"))[0].question == "Take the river path?")
    }

    @Test func orcaSpellsTheStatusWithAnUnderscoreAndBothSpellingsMeanNeedsYou() throws {
        let items = try OrcaJSON.items(from: Fixture.data("items-mixed-status"))
        #expect(items.map(\.status) == ["needs-you", "needs-you", "waiting"])
    }

    @Test func aQuestionAsOrcaSendsIt() throws {
        #expect(try OrcaJSON.items(from: Fixture.data("items-cora-remote"))[0].question
            == "Move the old jars to the cellar?")
    }

    @Test func emptyList() throws {
        #expect(try OrcaJSON.items(from: Fixture.data("items-empty")).isEmpty)
    }

    @Test func missingFieldsFallBackAndAnItemWithoutUidIsSkipped() throws {
        let items = try OrcaJSON.items(from: Fixture.data("items-missing-field"))
        #expect(items.map(\.uid) == ["item-ada-20"])
        #expect(items[0].question == nil)
        #expect(items[0].chatID == nil)
        #expect(items[0].since == Date(timeIntervalSince1970: 1_797_596_000))
    }

    @Test func anErrorReplyIsAnError() throws {
        #expect(throws: OrcaJSON.ParseError.orcaError(code: "not_found", message: "No bot named Nobody.")) {
            try OrcaJSON.items(from: Fixture.data("error"))
        }
        #expect(throws: OrcaJSON.ParseError.malformed) {
            try OrcaJSON.bots(from: Data("<html>".utf8))
        }
    }
}

@Suite("The real source over scripted Orca replies")
struct OrcaCLISourceTests {
    private let local = "bot item list --bot %@ --status needs-you --limit 100 --json"

    private func itemsCall(_ bot: String, environment: String? = nil) -> String {
        String(format: local, bot) + (environment.map { " --environment \($0)" } ?? "")
    }

    private func source(_ replies: [String: ScriptedRunner.Reply]) -> (OrcaCLISource, ScriptedRunner) {
        let runner = ScriptedRunner(replies)
        return (OrcaCLISource(runner: runner, localMacName: "Test Studio", otherMacsName: "Other Macs",
                              timeout: .seconds(1)), runner)
    }

    private var healthy: [String: ScriptedRunner.Reply] {
        [
            "environment list --json": .fixture("environment-list"),
            "bot list --json": .fixture("bot-list-local"),
            "bot list --json --environment env-workshop": .fixture("bot-list-remote"),
            itemsCall("Ada - Builder"): .fixture("items-ada"),
            itemsCall("Basil - Scout"): .fixture("items-basil-paused"),
            itemsCall("Cora - Keeper", environment: "env-workshop"): .fixture("items-cora-remote"),
        ]
    }

    @Test func everyBotOnEveryMacPausedBotsIncluded() async {
        let (source, _) = source(healthy)
        let snapshot = await source.fetchAll()
        #expect(Set(snapshot.items.map(\.uid)) == ["item-ada-12", "item-ada-15", "item-basil-3", "item-cora-7"])
        #expect(snapshot.macs.map(\.mac.name) == ["Test Studio", "Workshop Mini"])
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 3), .ok(itemCount: 1)])
        let cora = snapshot.items.first { $0.uid == "item-cora-7" }
        #expect(cora?.mac == Mac(id: "env-workshop", name: "Workshop Mini"))
        #expect(cora?.botName == "Cora - Keeper")
    }

    @Test func aRemoteBotListedOnThisMacIsNotCountedTwice() async {
        let (source, runner) = source(healthy)
        _ = await source.fetchAll()
        let coraCalls = runner.calls.filter { $0.contains("Cora - Keeper") }
        #expect(coraCalls.count == 1)
        #expect(coraCalls.first?.suffix(2) == ["--environment", "env-workshop"])
    }

    @Test func aSleepingMacIsUnreachableAndTheOthersStillCount() async {
        var replies = healthy
        replies["bot list --json --environment env-workshop"] = .timeout
        let (source, _) = source(replies)
        let snapshot = await source.fetchAll()
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 3), .unreachable])
        #expect(snapshot.items.count == 3)
    }

    @Test func aBotCallFailingPartWayMarksItsMacUnreachable() async {
        var replies = healthy
        replies[itemsCall("Basil - Scout")] = .fail
        let (source, _) = source(replies)
        let snapshot = await source.fetchAll()
        #expect(snapshot.macs.first?.status == .unreachable)
        #expect(snapshot.items.map(\.uid) == ["item-cora-7"])
    }

    @Test func orcaNotInstalled() async {
        let (source, _) = source(["environment list --json": .missingTool])
        let snapshot = await source.fetchAll()
        #expect(snapshot.items.isEmpty)
        #expect(snapshot.macs == [MacResult(mac: .local(named: "Test Studio"), status: .orcaMissing)])
    }

    @Test func noSavedEnvironmentsChecksThisMacOnly() async {
        var replies = healthy
        replies["environment list --json"] = .fixture("environment-list-empty")
        let (source, _) = source(replies)
        let snapshot = await source.fetchAll()
        #expect(snapshot.macs.map(\.mac.name) == ["Test Studio"])
    }

    @Test func itemsAsOrcaSpellsThemAreShownAndOthersLeftOut() async {
        let runner = ScriptedRunner([
            "environment list --json": .fixture("environment-list-empty"),
            "bot list --json": .fixture("bot-list-remote"),
            itemsCall("Cora - Keeper"): .fixture("items-mixed-status"),
        ])
        let source = OrcaCLISource(runner: runner, localMacName: "Test Studio")
        let snapshot = await source.fetchAll()
        #expect(snapshot.items.map(\.uid) == ["item-ada-30", "item-ada-31"])
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 2)])
    }

    @MainActor @Test(arguments: [ScriptedRunner.Reply.fail, .timeout, .fixture("error")])
    func aFailedListOfOtherMacsIsAWarningNotSilence(_ reply: ScriptedRunner.Reply) async {
        var replies = healthy
        replies["environment list --json"] = reply
        let (source, _) = source(replies)
        let snapshot = await source.fetchAll()
        #expect(snapshot.items.count == 3)
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 3), .unreachable])
        #expect(snapshot.macs.last?.mac == Mac.otherMacs(named: "Other Macs"))
        let state = NeedsYouStore.state(from: snapshot, checkedAt: Date())
        #expect(state.bell == .warning(count: 3))
    }

    @MainActor @Test func noMacAnsweringIsTheCrossedBellNotAnEmptyList() async {
        let (source, _) = source([
            "environment list --json": .fail,
            "bot list --json": .fail,
        ])
        let snapshot = await source.fetchAll()
        let state = NeedsYouStore.state(from: snapshot, checkedAt: Date())
        #expect(state.bell == .missing)
    }

    @Test func itemsNotNeedsYouAreLeftOut() async {
        let runner = ScriptedRunner([
            "environment list --json": .fixture("environment-list-empty"),
            "bot list --json": .fixture("bot-list-remote"),
            itemsCall("Cora - Keeper"): .fixture("items-missing-field"),
        ])
        let source = OrcaCLISource(runner: runner, localMacName: "Test Studio")
        let snapshot = await source.fetchAll()
        #expect(snapshot.items.map(\.uid) == ["item-ada-20"])
    }

    // A stuck call (one that never answers and ignores being cancelled) must not hold the list:
    // the check ends at the per-call timeout, the Mac that is stuck counts as not answering, and
    // every other Mac's items still show.
    private func timed(_ replies: [String: ScriptedRunner.Reply]) async -> (SourceSnapshot, Duration) {
        let runner = ScriptedRunner(replies)
        let source = OrcaCLISource(runner: runner, localMacName: "Test Studio",
                                   otherMacsName: "Other Macs", timeout: .milliseconds(300))
        let clock = ContinuousClock()
        let start = clock.now
        let snapshot = await source.fetchAll()
        return (snapshot, clock.now - start)
    }

    @Test func aStuckOtherMacDoesNotHoldThisMacsItems() async {
        var replies = healthy
        replies["bot list --json --environment env-workshop"] = .hang
        let (snapshot, took) = await timed(replies)
        #expect(took < .seconds(2))
        #expect(snapshot.items.count == 3)
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 3), .unreachable])
    }

    @Test func aStuckBotCallOnAnotherMacDoesNotHoldTheList() async {
        var replies = healthy
        replies[itemsCall("Cora - Keeper", environment: "env-workshop")] = .hang
        let (snapshot, took) = await timed(replies)
        #expect(took < .seconds(2))
        #expect(snapshot.items.count == 3)
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 3), .unreachable])
    }

    @Test func aStuckListOfOtherMacsStillShowsThisMacsItems() async {
        var replies = healthy
        replies["environment list --json"] = .hang
        let (snapshot, took) = await timed(replies)
        #expect(took < .seconds(2))
        #expect(snapshot.items.count == 3)
        #expect(snapshot.macs.map(\.status) == [.ok(itemCount: 3), .unreachable])
        #expect(snapshot.macs.last?.mac == Mac.otherMacs(named: "Other Macs"))
    }

    @Test func aStuckCallOnThisMacEndsTheCheckAtTheTimeout() async {
        var replies = healthy
        replies[itemsCall("Ada - Builder")] = .hang
        let (snapshot, took) = await timed(replies)
        #expect(took < .seconds(2))
        #expect(snapshot.macs.map(\.status) == [.unreachable, .ok(itemCount: 1)])
        #expect(snapshot.items.map(\.uid) == ["item-cora-7"])
    }

    @MainActor @Test func endToEndThroughTheStore() async {
        let (source, _) = source(healthy)
        let now = Date(timeIntervalSince1970: 1_797_600_000)
        let state = await NeedsYouStore(source: source, clock: { now }).refresh()
        #expect(state.items.map(\.uid) == ["item-basil-3", "item-cora-7", "item-ada-12", "item-ada-15"])
        #expect(state.bell == .ringing(count: 4))
    }
}

@Suite("Open in Orca")
struct OpenerTests {
    @Test func aLocalItemOpensItsChatOnThisMac() {
        let item = Fixture.item("a")
        #expect(OpenPlan.plan(for: item).arguments ==
            ["bot", "chats", "open", "chat:a", "--bot", "Ada - Builder", "--focus", "--json"])
    }

    @Test func aRemoteItemOpensItsChatOnItsOwnMac() {
        let item = Fixture.item("r", mac: Fixture.mini, bot: "Cora - Keeper")
        #expect(OpenPlan.plan(for: item).arguments?.suffix(2) == ["--environment", "env-mini"])
    }

    @Test func anItemWithoutAChatJustBringsOrcaForward() {
        let item = NeedsYouItem(uid: "x", number: 1, title: "T", question: nil, botName: "Ada - Builder",
                                mac: Fixture.studio, since: Fixture.base, chatID: nil)
        let plan = OpenPlan.plan(for: item)
        #expect(plan.arguments == nil)
        #expect(plan.activatesOrca)
    }

    @Test func theToolIsFoundInsideTheOrcaAppFirst() {
        let locator = OrcaToolLocator(homeDirectory: "/Users/test", isExecutable: { _ in true })
        #expect(locator.locate() == "/Applications/Orca.app/Contents/Resources/bin/orca")
        let userInstall = OrcaToolLocator(homeDirectory: "/Users/test", isExecutable: { $0.hasPrefix("/Users/test") })
        #expect(userInstall.locate() == "/Users/test/Applications/Orca.app/Contents/Resources/bin/orca")
        #expect(OrcaToolLocator(isExecutable: { _ in false }).locate() == nil)
    }
}
