import Foundation

/// How to open one item in Orca.
///
/// Orca has no link for an item (its only link scheme is for pairing), and no command that
/// shows a given item. What it has is `orca bot chats open <chat-id> --bot <name> --focus`,
/// which gives the item's chat its tab and makes it the active tab, plus the item's own chat
/// id in `bot item list`. So the app opens the item's chat on the Mac the item lives on and
/// brings Orca forward. An item with no chat just brings Orca forward.
public struct OpenPlan: Equatable, Sendable {
    /// Arguments for `orca`, or nil when there is no chat to open.
    public let arguments: [String]?
    /// Always bring the Orca app forward afterwards.
    public let activatesOrca: Bool

    public init(arguments: [String]?, activatesOrca: Bool = true) {
        self.arguments = arguments
        self.activatesOrca = activatesOrca
    }

    public static func plan(for item: NeedsYouItem) -> OpenPlan {
        guard let chatID = item.chatID else { return OpenPlan(arguments: nil) }
        var arguments = ["bot", "chats", "open", chatID, "--bot", item.botName, "--focus", "--json"]
        if !item.mac.isLocal {
            arguments += ["--environment", item.mac.id]
        }
        return OpenPlan(arguments: arguments)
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
