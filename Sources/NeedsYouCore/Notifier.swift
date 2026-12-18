import Foundation

/// Quiet hours: banners arrive silently from 23:30 to 11:00 (fixed in v1).
public struct QuietHours: Equatable, Sendable {
    /// Minutes after midnight.
    public let start: Int
    public let end: Int

    public static let standard = QuietHours(start: 23 * 60 + 30, end: 11 * 60)

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if start <= end { return minute >= start && minute < end }
        // Wraps past midnight.
        return minute >= start || minute < end
    }
}

public struct NotifierSettings: Equatable, Sendable {
    public var bannersOn: Bool
    public var quietHoursOn: Bool

    public init(bannersOn: Bool = true, quietHoursOn: Bool = true) {
        self.bannersOn = bannersOn
        self.quietHoursOn = quietHoursOn
    }
}

/// One banner to post.
public struct Banner: Equatable, Sendable {
    public let item: NeedsYouItem
    /// Inside quiet hours: posted without sound and without interrupting.
    public let silent: Bool

    public init(item: NeedsYouItem, silent: Bool) {
        self.item = item
        self.silent = silent
    }
}

/// Decides which items get a banner. One banner per item when it first turns Needs you, never
/// a second for the same item. The memory of an item is dropped once it leaves Needs you, so a
/// return notifies again. The first snapshot after launch notifies nothing.
///
/// Items on a Mac that did not answer are not "gone": their memory is kept, so a Mac that
/// drops off and comes back does not repeat its banners.
public struct Notifier: Sendable {
    public private(set) var notified: Set<NeedsYouItem.ID> = []
    public private(set) var primed = false
    public let quietHours: QuietHours
    public let calendar: Calendar

    public init(quietHours: QuietHours = .standard, calendar: Calendar = .current) {
        self.quietHours = quietHours
        self.calendar = calendar
    }

    public mutating func banners(
        for state: NeedsYouState,
        settings: NotifierSettings,
        now: Date
    ) -> [Banner] {
        // Before any check has run there is nothing to compare against.
        guard state.checkedAt != nil else { return [] }

        let answered = Set(state.answeringMacs.map(\.id))
        let current = Set(state.items.map(\.id))
        // Forget items that left Needs you on a Mac that answered. Keep the rest.
        notified = notified.filter { current.contains($0) || !answered.contains($0.macID) }

        let fresh = state.items.filter { !notified.contains($0.id) }
        notified.formUnion(fresh.map(\.id))

        guard primed else {
            primed = true
            return []
        }
        guard settings.bannersOn else { return [] }

        let silent = settings.quietHoursOn && quietHours.contains(now, calendar: calendar)
        return fresh.map { Banner(item: $0, silent: silent) }
    }
}
