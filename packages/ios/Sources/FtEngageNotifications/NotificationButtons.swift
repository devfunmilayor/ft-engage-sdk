import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// The buttons of an FT.Engage push, read in the extension: id and label, up to 3, using the same rules as the SDK.
public enum FtEngageNotificationButtons {
    public static func parse(_ payload: [AnyHashable: Any]) -> [(id: String, label: String)] {
        guard payload["probe"] == nil, let step = payload["stepId"] as? String, !step.isEmpty, step.count <= 64,
              let raw = payload["buttons"] as? String, let bytes = raw.data(using: .utf8),
              let list = (try? JSONSerialization.jsonObject(with: bytes)) as? [Any] else { return [] }
        var out: [(id: String, label: String)] = []
        for entry in list {
            if out.count == 3 { break }
            guard let b = entry as? [String: Any], let id = b["id"] as? String, let label = b["label"] as? String,
                  id.range(of: "^[a-z0-9_-]{1,16}$", options: .regularExpression) != nil,
                  !label.trimmingCharacters(in: .whitespaces).isEmpty, label.count <= 40 else { continue }
            out.append((id, label))
        }
        return out
    }

    /// A category id that is the same for the same buttons, so each set is registered once.
    public static func category(_ buttons: [(id: String, label: String)]) -> String {
        var hash: UInt64 = 5381
        for byte in buttons.map({ "\($0.id)=\($0.label)" }).joined(separator: "|").utf8 { hash = (hash &* 33) ^ UInt64(byte) }
        return "ftengage.\(String(hash, radix: 36))"
    }

    #if canImport(UserNotifications) && os(iOS)
    /// Registers the buttons as a notification category next to the app's own ones, and returns its id.
    static func register(_ buttons: [(id: String, label: String)], done: @escaping (String) -> Void) {
        let id = category(buttons)
        let center = UNUserNotificationCenter.current()
        center.getNotificationCategories { existing in
            if existing.contains(where: { $0.identifier == id }) { return done(id) }
            let actions = buttons.map { UNNotificationAction(identifier: $0.id, title: $0.label, options: [.foreground]) }
            let ours = existing.filter { $0.identifier.hasPrefix("ftengage.") }.prefix(20)
            let others = existing.filter { !$0.identifier.hasPrefix("ftengage.") }
            center.setNotificationCategories(Set(others).union(ours).union([UNNotificationCategory(identifier: id, actions: actions, intentIdentifiers: [], options: [])]))
            done(id)
        }
    }
    #endif
}
