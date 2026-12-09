import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// A button on an FT.Engage notification: its id, the label shown, and where it opens, if anywhere.
public struct PushButton: Equatable, Sendable {
    public let id: String
    public let label: String
    public let link: String?
}

/// The buttons a notification of ours carries, up to 3. Entries that are not valid are left out.
public func pushButtons(_ payload: [AnyHashable: Any]) -> [PushButton] {
    guard pushSend(payload) != nil, let raw = payload["buttons"] as? String, let bytes = raw.data(using: .utf8),
          let list = (try? JSONSerialization.jsonObject(with: bytes)) as? [Any] else { return [] }
    var out: [PushButton] = []
    for entry in list {
        if out.count == 3 { break }
        guard let b = entry as? [String: Any], let id = b["id"] as? String, let label = b["label"] as? String else { continue }
        guard id.range(of: "^[a-z0-9_-]{1,16}$", options: .regularExpression) != nil,
              !label.trimmingCharacters(in: .whitespaces).isEmpty, label.count <= 40 else { continue }
        let link = (b["link"] as? String).flatMap { $0.range(of: "^\\S{1,500}$", options: .regularExpression) != nil ? $0 : nil }
        out.append(PushButton(id: id, label: label, link: link))
    }
    return out
}

/// Where a tap opens: the tapped button's own link, or the notification's deep link. Nil when the push is not ours.
public func pushTarget(_ payload: [AnyHashable: Any], button: String? = nil) -> String? {
    guard pushSend(payload) != nil else { return nil }
    return pushButtons(payload).first { $0.id == button }?.link ?? pushLink(payload)
}

#if canImport(UserNotifications) && os(iOS)
@MainActor
private var chatOpener: ((String) -> Void)?

public extension FtEngagePush {
    /// Called with the chat's id when the person taps a support chat reply, so the app can show its chat screen, for
    /// example by presenting `EngageChatView(chat: chat)`. Set it once at launch.
    @MainActor static var onChatOpened: ((String) -> Void)? {
        get { chatOpener }
        set { chatOpener = newValue }
    }

    /// Reports a tap from `userNotificationCenter(_:didReceive:)`, including the button tapped, and returns where to
    /// go: the button's link or the campaign's deep link. Buttons need the `FtEngageNotifications` extension. A support
    /// chat reply goes to `onChatOpened` instead and returns nil.
    @discardableResult
    static func opened(_ engage: FtEngage, response: UNNotificationResponse) async -> String? {
        let action = response.actionIdentifier
        let button = action == UNNotificationDefaultActionIdentifier || action == UNNotificationDismissActionIdentifier ? nil : action
        let payload = response.notification.request.content.userInfo
        let link = await engage.pushOpened(payload, button: button)
        if let chat = chatPushConversation(payload) {
            await MainActor.run { chatOpener?(chat) }
            return nil
        }
        return link
    }
}
#endif
