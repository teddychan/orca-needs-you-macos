import Foundation

/// What the bell in the menu bar shows.
public enum BellState: Hashable, Sendable {
    /// Nothing waits: the outline bell, in the menu bar colour.
    case quiet
    /// Items wait: the ringing bell, orange (or the menu bar colour if that setting is off),
    /// with the count inside.
    case ringing(count: Int)
    /// At least one Mac did not answer: the ringing bell, yellow, with the count from the Macs
    /// that did. A missing Mac never looks like zero items.
    case warning(count: Int)
    /// Orca is not installed, or no Mac answered: the crossed-out grey bell.
    case missing

    /// The text inside the bell: 1 to 9, then "9+"; nothing at zero or when Orca is missing.
    public var badge: String? {
        switch self {
        case .quiet, .missing:
            return nil
        case .ringing(let count), .warning(let count):
            return Self.badge(for: count)
        }
    }

    public static func badge(for count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 9 ? "9+" : String(count)
    }
}

/// The latest snapshot, worked out for display.
public struct NeedsYouState: Equatable, Sendable {
    /// Every waiting item, oldest first.
    public let items: [NeedsYouItem]
    /// One result per Mac checked, this Mac first.
    public let macs: [MacResult]
    /// When the snapshot was taken; nil before the first check.
    public let checkedAt: Date?

    public init(items: [NeedsYouItem], macs: [MacResult], checkedAt: Date?) {
        self.items = items
        self.macs = macs
        self.checkedAt = checkedAt
    }

    public static let initial = NeedsYouState(items: [], macs: [], checkedAt: nil)

    public var count: Int { items.count }

    public var orcaMissing: Bool {
        macs.contains { $0.status == .orcaMissing }
    }

    public var unreachableMacs: [Mac] {
        macs.filter { $0.status == .unreachable }.map(\.mac)
    }

    public var answeringMacs: [Mac] {
        macs.filter { result in
            if case .ok = result.status { return true }
            return false
        }.map(\.mac)
    }

    public var bell: BellState {
        // Before the first check nothing is known; show the quiet bell rather than a warning.
        guard checkedAt != nil else { return .quiet }
        if orcaMissing || answeringMacs.isEmpty { return .missing }
        if !unreachableMacs.isEmpty { return .warning(count: count) }
        return count > 0 ? .ringing(count: count) : .quiet
    }
}

/// Holds the latest snapshot from the Orca source. Pure logic: the source and the clock are
/// given to it, so tests drive it with scripted snapshots and a fixed time.
@MainActor
public final class NeedsYouStore {
    private let source: any OrcaSource
    private let clock: @Sendable () -> Date

    public private(set) var state: NeedsYouState = .initial

    public init(source: any OrcaSource, clock: @escaping @Sendable () -> Date) {
        self.source = source
        self.clock = clock
    }

    /// Runs one check and returns the new state.
    @discardableResult
    public func refresh() async -> NeedsYouState {
        let snapshot = await source.fetchAll()
        state = Self.state(from: snapshot, checkedAt: clock())
        return state
    }

    public static func state(from snapshot: SourceSnapshot, checkedAt: Date) -> NeedsYouState {
        // Oldest first; ties broken by Mac and number so the order never flickers.
        let ordered = snapshot.items.sorted { a, b in
            if a.since != b.since { return a.since < b.since }
            if a.mac.id != b.mac.id { return a.mac.id < b.mac.id }
            return a.number < b.number
        }
        let macs = snapshot.macs.sorted { a, b in
            if a.mac.isLocal != b.mac.isLocal { return a.mac.isLocal }
            return a.mac.name.localizedStandardCompare(b.mac.name) == .orderedAscending
        }
        return NeedsYouState(items: ordered, macs: macs, checkedAt: checkedAt)
    }
}

/// How long an item has waited, in the unit the menu shows.
public struct Wait: Equatable, Sendable {
    public enum Amount: Equatable, Sendable {
        case justNow
        case minutes(Int)
        case hours(Int)
        case days(Int)
    }

    public let seconds: TimeInterval

    public init(since: Date, now: Date) {
        seconds = max(0, now.timeIntervalSince(since))
    }

    /// A wait of one hour or more shows in orange.
    public var isLong: Bool { seconds >= 3600 }

    public var amount: Amount {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return .justNow }
        if minutes < 60 { return .minutes(minutes) }
        let hours = minutes / 60
        if hours < 24 { return .hours(hours) }
        return .days(hours / 24)
    }
}
