import DragonKit
import Foundation
import NeedsYouCore

/// Every visible string goes through the localization table (English only for now).
@MainActor
enum Format {
    static func header(count: Int) -> String {
        switch count {
        case 0: return L("app.menu.nothing")
        case 1: return L("app.menu.header.one")
        default: return String(format: L("app.menu.header.many"), count)
        }
    }

    static func wait(_ wait: Wait) -> String {
        switch wait.amount {
        case .justNow: return L("app.wait.now")
        case .minutes(let n): return String(format: L("app.wait.minutes"), n)
        case .hours(let n): return String(format: L("app.wait.hours"), n)
        case .days(let n): return String(format: L("app.wait.days"), n)
        }
    }

    static func checkedAgo(_ date: Date?, now: Date) -> String {
        guard let date else { return L("app.menu.checking") }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return String(format: L("app.menu.checked.seconds"), seconds) }
        return String(format: L("app.menu.checked.minutes"), seconds / 60)
    }

    /// "Desk Mac · Workshop Mini · checked 20 s ago"
    static func subtitle(_ state: NeedsYouState, now: Date) -> String {
        let names = state.macs.map(\.mac.name)
        return (names + [checkedAgo(state.checkedAt, now: now)]).joined(separator: " · ")
    }

    /// The warning under the header, or nil when every Mac answered.
    static func problem(_ state: NeedsYouState) -> String? {
        guard state.checkedAt != nil else { return nil }
        if state.orcaMissing { return L("app.menu.orcaMissing") }
        if state.answeringMacs.isEmpty { return L("app.menu.noMacAnswered") }
        let unreachable = state.unreachableMacs
        if unreachable.count == 1, unreachable[0].isOtherMacs { return L("app.menu.otherMacsUnreachable") }
        let missing = unreachable.map(\.name)
        switch missing.count {
        case 0: return nil
        case 1: return String(format: L("app.menu.macUnreachable.one"), missing[0])
        default: return String(format: L("app.menu.macUnreachable.many"), missing.joined(separator: ", "))
        }
    }

    /// What the menu says after Open in Orca, for an outcome that needs a message.
    static func openMessage(_ outcome: OpenOutcome, item: NeedsYouItem) -> String {
        switch outcome {
        case .shown, .noChat: return ""
        case .notFocused: return String(format: L("app.open.notFocused"), item.botName)
        case .openedOnItsMac(let mac): return String(format: L("app.open.onOtherMac"), mac.name)
        case .noChatOnItsMac(let mac): return String(format: L("app.open.noChatOnOtherMac"), mac.name, mac.name)
        case .failed(.orcaMissing): return L("app.menu.orcaMissing")
        case .failed(.timedOut): return L("app.open.timedOut")
        case .failed(.orca(let message)): return String(format: L("app.open.orcaError"), message)
        case .failed(.unreadable): return L("app.open.failed")
        }
    }

    static func macStatus(_ status: MacStatus) -> String {
        switch status {
        case .ok(let count):
            switch count {
            case 0: return L("app.macs.connected.none")
            case 1: return L("app.macs.connected.one")
            default: return String(format: L("app.macs.connected.many"), count)
            }
        case .unreachable: return L("app.macs.unreachable")
        case .orcaMissing: return L("app.macs.orcaMissing")
        }
    }

    static func intervalLabel(_ seconds: Int) -> String {
        switch seconds {
        case 30: return L("app.general.interval.30s")
        case 60: return L("app.general.interval.1m")
        default: return String(format: L("app.general.interval.minutes"), seconds / 60)
        }
    }

    static func bellDescription(_ bell: BellState) -> String {
        switch bell {
        case .quiet: return L("app.menu.nothing")
        case .ringing(let count): return header(count: count)
        case .warning(let count): return header(count: count) + ". " + L("app.bell.warning")
        case .missing: return L("app.bell.missing")
        }
    }
}
