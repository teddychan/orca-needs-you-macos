import DragonKit
import Foundation
import NeedsYouCore
import UserNotifications

/// Posts the macOS notifications the Notifier decided on, and opens the item when one is
/// clicked. Inside quiet hours a banner is posted without sound and without interrupting.
@MainActor
final class NotificationPoster: NSObject {
    private let center = UNUserNotificationCenter.current()
    var onOpen: ((NeedsYouItem) -> Void)?

    func start() {
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(_ banner: Banner) {
        let item = banner.item
        let content = UNMutableNotificationContent()
        content.title = String(format: L("app.banner.title"), item.botName)
        content.subtitle = item.title
        content.body = item.question ?? ""
        content.sound = banner.silent ? nil : .default
        content.interruptionLevel = banner.silent ? .passive : .active
        content.threadIdentifier = item.mac.id
        content.userInfo = Payload(item: item).dictionary
        let request = UNNotificationRequest(
            identifier: "\(item.mac.id)/\(item.uid)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }
}

extension NotificationPoster: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let payload = Payload(response.notification.request.content.userInfo) else { return }
        await MainActor.run { onOpen?(payload.item) }
    }
}

/// What a notification carries so a click can open its item, even after a relaunch.
private struct Payload: Sendable {
    let item: NeedsYouItem

    init(item: NeedsYouItem) { self.item = item }

    init?(_ info: [AnyHashable: Any]) {
        guard let uid = info["uid"] as? String,
              let macID = info["macID"] as? String,
              let macName = info["macName"] as? String,
              let bot = info["bot"] as? String else { return nil }
        item = NeedsYouItem(
            uid: uid,
            number: info["number"] as? Int ?? 0,
            title: info["title"] as? String ?? "",
            question: nil,
            botName: bot,
            mac: Mac(id: macID, name: macName),
            since: Date(),
            chatID: info["chatID"] as? String,
            worktreeID: info["worktreeID"] as? String
        )
    }

    var dictionary: [String: Any] {
        var info: [String: Any] = [
            "uid": item.uid,
            "macID": item.mac.id,
            "macName": item.mac.name,
            "bot": item.botName,
            "number": item.number,
            "title": item.title,
        ]
        if let chatID = item.chatID { info["chatID"] = chatID }
        if let worktreeID = item.worktreeID { info["worktreeID"] = worktreeID }
        return info
    }
}
