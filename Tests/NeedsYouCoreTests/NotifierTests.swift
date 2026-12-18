import Foundation
import Testing
@testable import NeedsYouCore

@MainActor
@Suite("Which notifications fire")
struct NotifierTests {
    let clock = TestClock(Fixture.at(hour: 14, minute: 0))
    let notifier = NotifierBox(Notifier(calendar: Fixture.calendar))

    /// Runs one check through the store and the notifier, as the app does.
    private func check(
        _ store: NeedsYouStore,
        settings: NotifierSettings = NotifierSettings()
    ) async -> [Banner] {
        let state = await store.refresh()
        return notifier.value.banners(for: state, settings: settings, now: clock.now)
    }

    private func store(_ snapshots: [SourceSnapshot]) -> NeedsYouStore {
        let clock = self.clock
        return NeedsYouStore(source: FakeSource(snapshots), clock: { clock.now })
    }

    @Test func itemsAlreadyWaitingAtLaunchNotifyNothing() async {
        let store = store([Fixture.snapshot([Fixture.item("a"), Fixture.item("b")])])
        #expect(await check(store).isEmpty)
        #expect(await check(store).isEmpty)
    }

    @Test func aNewItemNotifiesOnce() async {
        let store = store([
            Fixture.snapshot([Fixture.item("a")]),
            Fixture.snapshot([Fixture.item("a"), Fixture.item("b")]),
            Fixture.snapshot([Fixture.item("a"), Fixture.item("b")]),
        ])
        _ = await check(store)
        let second = await check(store)
        #expect(second.map(\.item.uid) == ["b"])
        #expect(second.allSatisfy { !$0.silent })
        #expect(await check(store).isEmpty)
    }

    @Test func anItemThatLeavesAndReturnsNotifiesAgain() async {
        let store = store([
            Fixture.snapshot([]),
            Fixture.snapshot([Fixture.item("a")]),
            Fixture.snapshot([]),
            Fixture.snapshot([Fixture.item("a")]),
        ])
        _ = await check(store)
        #expect(await check(store).map(\.item.uid) == ["a"])
        #expect(await check(store).isEmpty)
        #expect(await check(store).map(\.item.uid) == ["a"])
    }

    @Test func aMacDroppingOffAndComingBackDoesNotRepeatItsBanners() async {
        let remote = Fixture.item("r", mac: Fixture.mini)
        let store = store([
            Fixture.snapshot([]),
            Fixture.snapshot([remote]),
            Fixture.snapshot([], unreachable: [Fixture.mini]),
            Fixture.snapshot([remote]),
        ])
        _ = await check(store)
        #expect(await check(store).map(\.item.uid) == ["r"])
        #expect(await check(store).isEmpty)
        #expect(await check(store).isEmpty)
    }

    @Test func theSameUidOnTwoMacsIsTwoItems() async {
        let store = store([
            Fixture.snapshot([Fixture.item("same")]),
            Fixture.snapshot([Fixture.item("same"), Fixture.item("same", mac: Fixture.mini)]),
        ])
        _ = await check(store)
        let banners = await check(store)
        #expect(banners.map(\.item.mac) == [Fixture.mini])
    }

    @Test func bannersOffPostsNothingAndDoesNotFloodWhenTurnedBackOn() async {
        let store = store([
            Fixture.snapshot([]),
            Fixture.snapshot([Fixture.item("a")]),
            Fixture.snapshot([Fixture.item("a")]),
        ])
        let off = NotifierSettings(bannersOn: false)
        _ = await check(store, settings: off)
        #expect(await check(store, settings: off).isEmpty)
        #expect(await check(store).isEmpty)
    }

    @Test(arguments: [
        (23, 29, false),
        (23, 30, true),
        (2, 0, true),
        (10, 59, true),
        (11, 0, false),
    ])
    func quietHoursAreSilentFrom2330To1100(hour: Int, minute: Int, silent: Bool) async {
        let store = store([Fixture.snapshot([]), Fixture.snapshot([Fixture.item("a")])])
        _ = await check(store)
        clock.set(Fixture.at(hour: hour, minute: minute))
        let banners = await check(store)
        #expect(banners.count == 1)
        #expect(banners.first?.silent == silent)
    }

    @Test func quietHoursOffKeepsTheSound() async {
        let store = store([Fixture.snapshot([]), Fixture.snapshot([Fixture.item("a")])])
        _ = await check(store)
        clock.set(Fixture.at(hour: 3, minute: 0))
        let banners = await check(store, settings: NotifierSettings(quietHoursOn: false))
        #expect(banners.first?.silent == false)
    }
}

/// The notifier is a value the app keeps in one place; the tests keep it in this box.
@MainActor
final class NotifierBox {
    var value: Notifier
    init(_ value: Notifier) { self.value = value }
}
