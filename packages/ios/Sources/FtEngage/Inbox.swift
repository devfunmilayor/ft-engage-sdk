import Foundation

/// A button on an inbox card.
public struct InboxButton: Sendable, Equatable {
    public let label: String
    public let link: String?
}

/// One message in the App Inbox.
public struct InboxMessage: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let body: String
    public let imageUrl: URL?
    public let deepLink: String?
    public let createdAt: Date?
    public var read: Bool
    /// How the campaign asked for the title and text to be set, when it did. Use them in your inbox screen.
    public var titleFont: InAppFont? = nil
    public var bodyFont: InAppFont? = nil
    /// Up to two, each with where it goes.
    public var buttons: [InboxButton] = []
    public var category: String? = nil
    /// Kept at the top of the inbox. The messages already come in that order.
    public var pinned: Bool = false
    /// Set when the campaign chose how long the message stays.
    public var expiresAt: Date? = nil
}

/// The App Inbox: messages from inbox campaigns, newest first.
public struct Inbox: Sendable, Equatable {
    public var messages: [InboxMessage]
    public var unread: Int { messages.filter { !$0.read }.count }

    /// Reads the server's answer, keeping only well-formed messages.
    public static func parse(_ data: Data) -> Inbox? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let rows = json["messages"] as? [[String: Any]] ?? []
        func text(_ v: Any?) -> String? { (v as? String).flatMap { $0.isEmpty ? nil : $0 } }
        func date(_ v: Any?) -> Date? { text(v).flatMap { ISO8601DateFormatter.engage.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } }
        func buttons(_ v: Any?) -> [InboxButton] {
            let found = (v as? [[String: Any]] ?? []).compactMap { b in text(b["label"]).map { InboxButton(label: $0, link: text(b["link"])) } }
            return Array(found.prefix(2))
        }
        return Inbox(messages: rows.compactMap { r in
            guard let id = text(r["id"]), let title = text(r["title"]) else { return nil }
            let style = r["style"] as? [String: Any]
            return InboxMessage(
                id: id,
                title: title,
                body: r["body"] as? String ?? "",
                imageUrl: text(r["imageUrl"]).flatMap(URL.init(string:)),
                deepLink: text(r["deepLink"]),
                createdAt: date(r["createdAt"]),
                read: r["read"] as? Bool ?? false,
                titleFont: InAppFont.parse(style?["title"]),
                bodyFont: InAppFont.parse(style?["body"]),
                buttons: buttons(r["buttons"]),
                category: text(r["category"]),
                pinned: r["pinned"] as? Bool ?? false,
                expiresAt: date(r["expiresAt"])
            )
        })
    }
}

/// The deep link set on the campaign a notification came from, or nil.
public func pushLink(_ payload: [AnyHashable: Any]) -> String? {
    guard let link = payload["deepLink"] as? String, !link.isEmpty, link.count <= 500 else { return nil }
    return link
}
