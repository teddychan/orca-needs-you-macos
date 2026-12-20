import Foundation

/// Parses the JSON Orca's command-line tool prints with `--json`.
///
/// Every reply is an envelope: `{"ok": true, "result": {...}}` or
/// `{"ok": false, "error": {"code": "...", "message": "..."}}`. Fields the app does not use
/// are ignored, and optional ones may be missing, so a new Orca field never breaks a check.
public enum OrcaJSON {
    public enum ParseError: Error, Equatable {
        case orcaError(code: String, message: String)
        case malformed
    }

    public struct Bot: Equatable, Sendable {
        public let id: String
        public let name: String
        public let paused: Bool
    }

    public struct Environment: Equatable, Sendable {
        public let id: String
        public let name: String
    }

    public struct Item: Equatable, Sendable {
        public let uid: String
        public let number: Int
        public let title: String
        public let question: String?
        public let status: String
        public let since: Date
        public let chatID: String?
    }

    /// The bots that live on the Orca that answered. `bot list` also lists the bots of paired
    /// servers (they carry a `server` field); those are fetched from their own Mac instead, so
    /// they are left out here and never counted twice.
    public static func bots(from data: Data) throws -> [Bot] {
        let result = try unwrap(data)
        guard let rows = result["bots"] as? [[String: Any]] else { throw ParseError.malformed }
        return rows.compactMap { row in
            guard row["server"] == nil,
                  let name = row["name"] as? String, !name.isEmpty else { return nil }
            return Bot(
                id: row["id"] as? String ?? name,
                name: name,
                paused: row["paused"] as? Bool ?? false
            )
        }
    }

    public static func environments(from data: Data) throws -> [Environment] {
        let result = try unwrap(data)
        guard let rows = result["environments"] as? [[String: Any]] else {
            throw ParseError.malformed
        }
        return rows.compactMap { row in
            guard let id = row["id"] as? String, !id.isEmpty else { return nil }
            let name = (row["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            return Environment(id: id, name: name)
        }
    }

    /// The items of one bot. An item without a `uid` cannot be told apart from another and is
    /// skipped; one without a time falls back to its last activity, then its creation.
    public static func items(from data: Data) throws -> [Item] {
        let result = try unwrap(data)
        guard let rows = result["items"] as? [[String: Any]] else { throw ParseError.malformed }
        return rows.compactMap { row in
            guard let uid = row["uid"] as? String, !uid.isEmpty,
                  let millis = number(row["updatedAt"])
                    ?? number(row["lastActivityAt"])
                    ?? number(row["createdAt"]) else { return nil }
            let chat = row["chat"] as? [String: Any]
            return Item(
                uid: uid,
                number: Int(number(row["number"]) ?? 0),
                title: (row["title"] as? String) ?? "",
                question: question(from: row["question"]),
                status: status(from: row["status"]),
                since: Date(timeIntervalSince1970: millis / 1000),
                chatID: (chat?["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            )
        }
    }

    /// One agent from `agent list`: a chat or a terminal agent in one of Orca's workspaces.
    public struct Agent: Equatable, Sendable {
        /// Orca's session id; a terminal agent has none until it first reports to Orca.
        public let sessionID: String?
        public let paneKey: String
        /// `chat` or `terminal`.
        public let kind: String
        /// `working`, `blocked`, `waiting` or `done`.
        public let state: String
        public let worktreeID: String
        /// The workspace's name as Orca's sidebar shows it; a bot's home is named after the bot.
        public let workspace: String
        public let title: String
        public let lastMessage: String?
        public let updatedAt: Date

        /// A bot's home is a folder workspace; every other chat lives in a worktree.
        public var isInFolder: Bool { worktreeID.hasPrefix("folder:") }
    }

    public static func agents(from data: Data) throws -> [Agent] {
        let result = try unwrap(data)
        guard let rows = result["agents"] as? [[String: Any]] else { throw ParseError.malformed }
        return rows.compactMap { row in
            guard let paneKey = row["paneKey"] as? String, !paneKey.isEmpty,
                  let worktreeID = row["worktreeId"] as? String, !worktreeID.isEmpty,
                  let millis = number(row["updatedAt"]) else { return nil }
            let workspace = (row["workspace"] as? String) ?? ""
            return Agent(
                sessionID: (row["orcaSessionId"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                paneKey: paneKey,
                kind: (row["kind"] as? String) ?? "",
                state: ((row["state"] as? String) ?? "").lowercased(),
                worktreeID: worktreeID,
                workspace: workspace,
                title: (row["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? workspace,
                lastMessage: question(from: row["lastAssistantMessage"]),
                updatedAt: Date(timeIntervalSince1970: millis / 1000)
            )
        }
    }

    /// Which bot owns each workspace, by the bot's id, from `worktree list`.
    public static func worktreeOwners(from data: Data) throws -> [String: String] {
        let result = try unwrap(data)
        guard let rows = result["worktrees"] as? [[String: Any]] else { throw ParseError.malformed }
        var owners: [String: String] = [:]
        for row in rows {
            guard let id = row["id"] as? String,
                  let owner = row["botOwner"] as? [String: Any],
                  let botID = owner["botId"] as? String, !botID.isEmpty else { continue }
            owners[id] = botID
        }
        return owners
    }

    /// Whether Orca answered a command with success; its error otherwise.
    public static func succeeded(_ data: Data) throws {
        _ = try unwrap(data)
    }

    /// Whether `bot chats open --focus` made the chat the active tab of the Orca window it
    /// opened in.
    public static func openedChatIsFocused(from data: Data) throws -> Bool {
        let result = try unwrap(data)
        return (result["focused"] as? Bool) ?? false
    }

    /// The status in one spelling: Orca writes `needs_you`, its `--status` flag takes
    /// `needs-you`; both read as `needs-you`.
    static func status(from value: Any?) -> String {
        ((value as? String) ?? "").lowercased().replacingOccurrences(of: "_", with: "-")
    }

    /// The question line. Orca may give it as text, as an object with the text in it, or as a
    /// list of questions (the first is shown).
    static func question(from value: Any?) -> String? {
        switch value {
        case let text as String:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case let object as [String: Any]:
            for key in ["text", "ask", "question", "line"] {
                if let found = question(from: object[key]) { return found }
            }
            return nil
        case let list as [Any]:
            for entry in list {
                if let found = question(from: entry) { return found }
            }
            return nil
        default:
            return nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        // JSON booleans also arrive as NSNumber; they are not times or numbers.
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue
    }

    private static func unwrap(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParseError.malformed
        }
        if (object["ok"] as? Bool) == false {
            let error = object["error"] as? [String: Any]
            throw ParseError.orcaError(
                code: error?["code"] as? String ?? "unknown",
                message: error?["message"] as? String ?? ""
            )
        }
        guard let result = object["result"] as? [String: Any] else { throw ParseError.malformed }
        return result
    }
}
