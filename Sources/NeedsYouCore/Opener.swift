import Foundation

/// How to open one item in Orca.
///
/// Orca has no link for an item (its only link scheme is for pairing), and no command that
/// shows a given item. What it has is `orca bot chats open <chat-id> --bot <name> --focus`,
/// which gives the item's chat its tab and makes it the active tab, plus the item's own chat
/// id in `bot item list`. So the app opens the item's chat on the Mac the item lives on.
///
/// For an item on another Mac that command opens the chat in the Orca window of that Mac, not
/// this one, and Orca has no command that shows another Mac's bot chat in this Mac's window.
/// So the opener says where the chat opened instead of bringing this Mac's Orca forward on an
/// unrelated tab, which looked like nothing happened.
public struct OpenPlan: Equatable, Sendable {
    /// Arguments for `orca`, or nil when there is no chat to open.
    public let arguments: [String]?

    public init(arguments: [String]?) {
        self.arguments = arguments
    }

    public static func plan(for item: NeedsYouItem) -> OpenPlan {
        var arguments: [String]
        if let chatID = item.chatID {
            arguments = ["bot", "chats", "open", chatID, "--bot", item.botName, "--focus", "--json"]
        } else if let worktreeID = item.worktreeID {
            // A chat waiting in a workspace is not one of the bot's own chats: Orca shows it by
            // opening its workspace.
            arguments = ["worktree", "activate", "--worktree", "id:\(worktreeID)", "--json"]
        } else {
            return OpenPlan(arguments: nil)
        }
        if !item.mac.isLocal {
            arguments += ["--environment", item.mac.id]
        }
        return OpenPlan(arguments: arguments)
    }
}

/// What came of pressing Open in Orca. Everything but `shown` and `noChat` is told to the
/// person in the menu: the button never does nothing in silence.
public enum OpenOutcome: Equatable, Sendable {
    /// The chat is the active tab in this Mac's Orca.
    case shown
    /// The item has no chat; this Mac's Orca is brought forward.
    case noChat
    /// The chat has its tab in this Mac's Orca, but Orca did not switch to it.
    case notFocused
    /// The chat opened in the Orca of the Mac the item lives on.
    case openedOnItsMac(Mac)
    /// The item lives on another Mac and has no chat to open.
    case noChatOnItsMac(Mac)
    case failed(OpenFailure)

    /// Bring this Mac's Orca forward: only when the item is on this Mac and the open worked.
    public var bringsOrcaForward: Bool {
        switch self {
        case .shown, .noChat, .notFocused: return true
        case .openedOnItsMac, .noChatOnItsMac, .failed: return false
        }
    }

    /// Show a message in the menu.
    public var needsMessage: Bool {
        switch self {
        case .shown, .noChat: return false
        case .notFocused, .openedOnItsMac, .noChatOnItsMac, .failed: return true
        }
    }
}

public enum OpenFailure: Equatable, Sendable {
    case orcaMissing
    case timedOut
    /// Orca answered with an error; its own message.
    case orca(message: String)
    /// Orca's reply could not be read.
    case unreadable
}

/// Opens an item's chat and reports what happened.
public struct ItemOpener: Sendable {
    private let runner: any CommandRunner
    private let timeout: Duration

    public init(runner: any CommandRunner, timeout: Duration = .seconds(15)) {
        self.runner = runner
        self.timeout = timeout
    }

    public func open(_ item: NeedsYouItem) async -> OpenOutcome {
        guard let arguments = OpenPlan.plan(for: item).arguments else {
            return item.mac.isLocal ? .noChat : .noChatOnItsMac(item.mac)
        }
        let result: CommandResult
        do {
            result = try await runner.run(arguments, timeout: timeout)
        } catch CommandError.toolMissing {
            return .failed(.orcaMissing)
        } catch {
            return .failed(.unreadable)
        }
        if result.timedOut { return .failed(.timedOut) }
        let focused: Bool
        do {
            // Opening a workspace shows it in front; only a bot chat reports whether it did.
            focused = item.chatID == nil
                ? try { try OrcaJSON.succeeded(result.stdout); return true }()
                : try OrcaJSON.openedChatIsFocused(from: result.stdout)
        } catch OrcaJSON.ParseError.orcaError(_, let message) {
            return .failed(.orca(message: message))
        } catch {
            return .failed(.unreadable)
        }
        guard result.exitCode == 0 else { return .failed(.unreadable) }
        if !item.mac.isLocal { return .openedOnItsMac(item.mac) }
        return focused ? .shown : .notFocused
    }
}

/// Finds Orca's command-line tool. A menu bar app does not get the shell's PATH, so the tool is
/// looked for inside the Orca app first, then in the usual install folders.
public struct OrcaToolLocator: Sendable {
    public let homeDirectory: String
    private let isExecutable: @Sendable (String) -> Bool

    public init(
        homeDirectory: String = NSHomeDirectory(),
        isExecutable: @escaping @Sendable (String) -> Bool = {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    ) {
        self.homeDirectory = homeDirectory
        self.isExecutable = isExecutable
    }

    public var candidates: [String] {
        [
            "/Applications/Orca.app/Contents/Resources/bin/orca",
            "\(homeDirectory)/Applications/Orca.app/Contents/Resources/bin/orca",
            "/opt/homebrew/bin/orca",
            "/usr/local/bin/orca",
        ]
    }

    public func locate() -> String? {
        candidates.first(where: isExecutable)
    }
}
