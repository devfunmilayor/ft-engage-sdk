import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Whether this device allows notifications.
public enum PushStatus: String, Sendable {
    case granted, denied, unknown
}

/// The FT.Engage send a notification belongs to, or nil when it is not one of ours or is a silent uninstall check.
public func pushSend(_ payload: [AnyHashable: Any]) -> String? {
    if payload["probe"] != nil { return nil }
    guard let id = payload["stepId"] as? String, !id.isEmpty, id.count <= 64 else { return nil }
    return id
}

/// The support chat a notification is about (a reply while the chat screen was closed), or nil.
public func chatPushConversation(_ payload: [AnyHashable: Any]) -> String? {
    guard payload["ftengage_type"] as? String == "chat", let id = payload["conversationId"] as? String,
          id.range(of: "^[0-9a-fA-F-]{36}$", options: .regularExpression) != nil else { return nil }
    return id
}

#if canImport(UserNotifications)
public enum FtEngagePush {
    /// Reads the notification permission from the system.
    public static func status() async -> PushStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .granted
        case .denied: return .denied
        default: return .unknown
        }
    }

    /// Asks for permission to show notifications, then reports the answer and token to FT.Engage.
    @discardableResult
    public static func requestPermission(_ engage: FtEngage, token: String? = nil) async -> PushStatus {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        let status: PushStatus = granted ? .granted : await status()
        await engage.setPush(status, token: token)
        return status
    }

    /// Reports the current permission with the push token, for example from Firebase Messaging's token callback.
    public static func sync(_ engage: FtEngage, token: String?) async {
        await engage.setPush(await status(), token: token)
    }
}
#endif
