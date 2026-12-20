import Foundation
import Testing
@testable import NeedsYouCore

/// What a person sees after pressing Open in Orca. It is never nothing: the chat in front on
/// this Mac, or a message in the menu that says why not.
@Suite("Open in Orca, what happens")
struct ItemOpenerTests {
    private let localCall = "bot chats open chat:a --bot Ada - Builder --focus --json"
    private let remoteCall = "bot chats open chat:r --bot Cora - Keeper --focus --json --environment env-mini"
    private let remoteItem = Fixture.item("r", mac: Fixture.mini, bot: "Cora - Keeper")

    private func open(
        _ item: NeedsYouItem,
        _ replies: [String: ScriptedRunner.Reply]
    ) async -> (OpenOutcome, ScriptedRunner) {
        let runner = ScriptedRunner(replies, fallback: .fail)
        let outcome = await ItemOpener(runner: runner, timeout: .seconds(1)).open(item)
        return (outcome, runner)
    }

    private func noChatItem(on mac: Mac) -> NeedsYouItem {
        NeedsYouItem(uid: "x", number: 1, title: "T", question: nil, botName: "Ada - Builder",
                     mac: mac, since: Fixture.base, chatID: nil)
    }

    @Test func aLocalChatOrcaSwitchedToIsShownAndOrcaComesForward() async {
        let (outcome, runner) = await open(Fixture.item("a"), [localCall: .fixture("chat-open-focused")])
        #expect(runner.calls.count == 1)
        #expect(outcome == .shown)
        #expect(outcome.bringsOrcaForward)
        #expect(outcome.needsMessage == false)
    }

    @Test func aChatOnAnotherMacOpensThereAndSaysSoInsteadOfDoingNothing() async {
        let (outcome, runner) = await open(remoteItem, [remoteCall: .fixture("chat-open-not-focused")])
        #expect(runner.calls.count == 1)
        #expect(outcome == .openedOnItsMac(Fixture.mini))
        #expect(outcome.needsMessage)
        // Bringing this Mac's Orca forward would show an unrelated tab and look like it worked.
        #expect(outcome.bringsOrcaForward == false)
    }

    @Test func aLocalChatOrcaDidNotSwitchToSaysSo() async {
        let (outcome, _) = await open(Fixture.item("a"), [localCall: .fixture("chat-open-not-focused")])
        #expect(outcome == .notFocused)
        #expect(outcome.needsMessage)
        #expect(outcome.bringsOrcaForward)
    }

    @Test func orcasOwnErrorIsShown() async {
        let (outcome, _) = await open(Fixture.item("a"), [localCall: .failedWith("chat-open-error")])
        #expect(outcome == .failed(.orca(message: "Ada - Builder has no chat session-gone.")))
        #expect(outcome.needsMessage)
        #expect(outcome.bringsOrcaForward == false)
    }

    @Test func everyOtherFailureIsAMessageToo() async {
        #expect(await open(Fixture.item("a"), [localCall: .missingTool]).0 == .failed(.orcaMissing))
        #expect(await open(Fixture.item("a"), [localCall: .timeout]).0 == .failed(.timedOut))
        #expect(await open(Fixture.item("a"), [localCall: .fail]).0 == .failed(.unreadable))
        #expect(await open(remoteItem, [remoteCall: .timeout]).0 == .failed(.timedOut))
        #expect(OpenOutcome.failed(.timedOut).needsMessage)
    }

    @Test func anItemWithoutAChatOnlyBringsOrcaForward() async {
        let (outcome, runner) = await open(noChatItem(on: Fixture.studio), [:])
        #expect(runner.calls.isEmpty)
        #expect(outcome == .noChat)
        #expect(outcome.bringsOrcaForward)
        #expect(outcome.needsMessage == false)
    }

    @Test func anItemWithoutAChatOnAnotherMacSaysWhereItIs() async {
        let (outcome, runner) = await open(noChatItem(on: Fixture.mini), [:])
        #expect(runner.calls.isEmpty)
        #expect(outcome == .noChatOnItsMac(Fixture.mini))
        #expect(outcome.needsMessage)
        #expect(outcome.bringsOrcaForward == false)
    }
}
