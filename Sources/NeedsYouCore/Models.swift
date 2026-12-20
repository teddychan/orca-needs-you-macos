import Foundation

/// One Mac whose Orca the app checks: this Mac, or a saved Orca environment.
public struct Mac: Hashable, Sendable, Identifiable {
    /// `local` for this Mac; the saved environment's id otherwise. Passed to
    /// `--environment` as is.
    public let id: String
    /// What the menu shows: this Mac's name, or the environment's name.
    public let name: String

    public var isLocal: Bool { id == Mac.localID }

    public static let localID = "local"

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static func local(named name: String) -> Mac {
        Mac(id: localID, name: name)
    }

    /// Stands for every saved environment when Orca could not list them, so the Macs it would
    /// have checked show as not answering instead of quietly vanishing.
    public static let otherMacsID = ":other-macs"

    public static func otherMacs(named name: String) -> Mac {
        Mac(id: otherMacsID, name: name)
    }

    public var isOtherMacs: Bool { id == Mac.otherMacsID }
}

/// Something that waits on the owner ("Needs you") on one Mac: a bot's item with that status,
/// or a chat whose agent stopped to ask the owner (Orca's agent state `waiting` or `blocked`).
/// Orca counts both in its own "needs you" badge, so the bell lists both.
public struct NeedsYouItem: Hashable, Sendable, Identifiable {
    /// An item is the same item only on the same Mac: `uid` plus the Mac it came from.
    public struct ID: Hashable, Sendable, Codable {
        public let uid: String
        public let macID: String

        public init(uid: String, macID: String) {
            self.uid = uid
            self.macID = macID
        }
    }

    public let uid: String
    public let number: Int
    public let title: String
    public let question: String?
    public let botName: String
    public let mac: Mac
    /// When the item last changed, which for a Needs you item is when it started waiting.
    public let since: Date
    /// The chat the item lives in, when Orca reports one. The opener lands there.
    public let chatID: String?
    /// For a waiting chat in a workspace (not a bot's home), the workspace Orca opens to show
    /// it. Bot chats and items use `chatID` instead.
    public let worktreeID: String?

    public var id: ID { ID(uid: uid, macID: mac.id) }

    public init(
        uid: String,
        number: Int,
        title: String,
        question: String?,
        botName: String,
        mac: Mac,
        since: Date,
        chatID: String?,
        worktreeID: String? = nil
    ) {
        self.uid = uid
        self.number = number
        self.title = title
        self.question = question
        self.botName = botName
        self.mac = mac
        self.since = since
        self.chatID = chatID
        self.worktreeID = worktreeID
    }
}

/// What a check learned about one Mac.
public enum MacStatus: Hashable, Sendable {
    /// Orca on that Mac answered; `itemCount` items wait there.
    case ok(itemCount: Int)
    /// That Mac did not answer in time, or answered with an error.
    case unreachable
    /// The Orca command-line tool is not on this Mac.
    case orcaMissing
}

public struct MacResult: Hashable, Sendable, Identifiable {
    public let mac: Mac
    public let status: MacStatus

    public var id: String { mac.id }

    public init(mac: Mac, status: MacStatus) {
        self.mac = mac
        self.status = status
    }
}

/// Everything one check of the Orca source returns.
public struct SourceSnapshot: Sendable, Equatable {
    public let items: [NeedsYouItem]
    public let macs: [MacResult]

    public init(items: [NeedsYouItem], macs: [MacResult]) {
        self.items = items
        self.macs = macs
    }
}

/// The one seam: "fetch all Needs you items from every reachable Mac". The real source runs
/// Orca's command-line tool; tests use a fake that returns scripted snapshots.
public protocol OrcaSource: Sendable {
    func fetchAll() async -> SourceSnapshot
}
