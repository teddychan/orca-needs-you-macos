import Foundation
import Testing
@testable import NeedsYouCore

@MainActor
@Suite("What the bell and the menu show")
struct NeedsYouStoreTests {
    let clock = TestClock(Fixture.base)

    private func store(_ snapshots: [SourceSnapshot]) -> NeedsYouStore {
        let clock = self.clock
        return NeedsYouStore(source: FakeSource(snapshots), clock: { clock.now })
    }

    @Test func nothingWaitingShowsTheQuietBell() async {
        let state = await store([Fixture.snapshot([])]).refresh()
        #expect(state.count == 0)
        #expect(state.bell == .quiet)
        #expect(state.bell.badge == nil)
    }

    @Test func beforeTheFirstCheckTheBellIsQuiet() {
        #expect(store([Fixture.snapshot([])]).state.bell == .quiet)
    }

    @Test func waitingItemsRingTheBellWithTheCount() async {
        let items = [Fixture.item("a"), Fixture.item("b", mac: Fixture.mini), Fixture.item("c")]
        let state = await store([Fixture.snapshot(items)]).refresh()
        #expect(state.count == 3)
        #expect(state.bell == .ringing(count: 3))
        #expect(state.bell.badge == "3")
    }

    @Test(arguments: [(1, "1"), (9, "9"), (10, "9+"), (42, "9+")])
    func theBadgeStopsAtNinePlus(count: Int, badge: String) async {
        let items = (0..<count).map { Fixture.item("i\($0)", number: $0) }
        let state = await store([Fixture.snapshot(items)]).refresh()
        #expect(state.bell.badge == badge)
        #expect(state.count == count)  // the menu header keeps the exact number
    }

    @Test func itemsAreOrderedOldestFirstAcrossBotsAndMacs() async {
        let items = [
            Fixture.item("new", minutesAgo: 2),
            Fixture.item("oldest", mac: Fixture.mini, bot: "Cora - Keeper", minutesAgo: 300),
            Fixture.item("middle", bot: "Basil - Scout", minutesAgo: 45),
        ]
        let state = await store([Fixture.snapshot(items)]).refresh()
        #expect(state.items.map(\.uid) == ["oldest", "middle", "new"])
    }

    @Test func thisMacIsListedFirstThenTheOthersByName() async {
        let other = Mac(id: "env-a", name: "A Laptop")
        let snapshot = SourceSnapshot(items: [], macs: [
            MacResult(mac: Fixture.mini, status: .ok(itemCount: 0)),
            MacResult(mac: other, status: .ok(itemCount: 0)),
            MacResult(mac: Fixture.studio, status: .ok(itemCount: 0)),
        ])
        let state = await store([snapshot]).refresh()
        #expect(state.macs.map(\.mac.name) == ["Test Studio", "A Laptop", "Test Mini"])
    }

    @Test func aMacThatDoesNotAnswerTurnsTheBellYellowWithTheReachableCount() async {
        let items = [Fixture.item("a"), Fixture.item("b")]
        let state = await store([Fixture.snapshot(items, unreachable: [Fixture.mini])]).refresh()
        #expect(state.bell == .warning(count: 2))
        #expect(state.bell.badge == "2")
        #expect(state.unreachableMacs == [Fixture.mini])
    }

    @Test func aMissingMacWithNothingElseWaitingStillWarns() async {
        let state = await store([Fixture.snapshot([], unreachable: [Fixture.mini])]).refresh()
        #expect(state.bell == .warning(count: 0))
        #expect(state.bell.badge == nil)
    }

    @Test func noMacAnsweringShowsTheCrossedOutBell() async {
        let snapshot = SourceSnapshot(items: [], macs: [
            MacResult(mac: Fixture.studio, status: .unreachable),
            MacResult(mac: Fixture.mini, status: .unreachable),
        ])
        let state = await store([snapshot]).refresh()
        #expect(state.bell == .missing)
    }

    @Test func orcaNotInstalledShowsTheCrossedOutBell() async {
        let snapshot = SourceSnapshot(items: [], macs: [MacResult(mac: Fixture.studio, status: .orcaMissing)])
        let state = await store([snapshot]).refresh()
        #expect(state.bell == .missing)
        #expect(state.orcaMissing)
    }

    @Test func theCheckTimeComesFromTheClock() async {
        let store = store([Fixture.snapshot([])])
        clock.advance(90)
        let state = await store.refresh()
        #expect(state.checkedAt == Fixture.base.addingTimeInterval(90))
    }

    @Test func checkNowPicksUpAnAnsweredItem() async {
        let store = store([
            Fixture.snapshot([Fixture.item("a"), Fixture.item("b")]),
            Fixture.snapshot([Fixture.item("b")]),
        ])
        #expect(await store.refresh().count == 2)
        #expect(await store.refresh().count == 1)
    }
}

@Suite("How long an item has waited")
struct WaitTests {
    @Test func underAnHourIsNotOrange() {
        let wait = Wait(since: Fixture.base.addingTimeInterval(-(59 * 60 + 59)), now: Fixture.base)
        #expect(!wait.isLong)
        #expect(wait.amount == .minutes(59))
    }

    @Test func oneHourTurnsOrange() {
        let wait = Wait(since: Fixture.base.addingTimeInterval(-3600), now: Fixture.base)
        #expect(wait.isLong)
        #expect(wait.amount == .hours(1))
    }

    @Test func unitsGrowWithTheWait() {
        func amount(_ seconds: TimeInterval) -> Wait.Amount {
            Wait(since: Fixture.base.addingTimeInterval(-seconds), now: Fixture.base).amount
        }
        #expect(amount(20) == .justNow)
        #expect(amount(4 * 60) == .minutes(4))
        #expect(amount(2 * 3600 + 59 * 60) == .hours(2))
        #expect(amount(50 * 3600) == .days(2))
    }

    @Test func aClockBehindTheItemNeverShowsANegativeWait() {
        let wait = Wait(since: Fixture.base.addingTimeInterval(30), now: Fixture.base)
        #expect(wait.amount == .justNow)
    }
}
