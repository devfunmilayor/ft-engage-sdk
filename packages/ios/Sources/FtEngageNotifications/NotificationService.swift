import Foundation
#if canImport(UserNotifications) && os(iOS)
import UserNotifications

/// Shows the image of an FT.Engage push on iOS. Add a Notification Service Extension to the app, link this
/// library to it, and make its principal class inherit `FtEngageNotificationService`.
open class FtEngageNotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?

    /// The image a payload asks for: Firebase's `fcm_options.image`, or the `image` FT.Engage adds to the data.
    public static func imageURL(_ payload: [AnyHashable: Any]) -> URL? {
        let options = payload["fcm_options"] as? [String: Any]
        let raw = options?["image"] as? String ?? payload["image"] as? String
        guard let raw, let url = URL(string: raw), url.scheme == "https" else { return nil }
        return url
    }

    open override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        let mutable = request.content.mutableCopy() as? UNMutableNotificationContent
        content = mutable
        guard let mutable, let url = Self.imageURL(request.content.userInfo) else {
            contentHandler(request.content)
            return
        }
        URLSession.shared.downloadTask(with: url) { file, response, _ in
            defer { contentHandler(mutable) }
            guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
            let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
            guard (try? FileManager.default.moveItem(at: file, to: target)) != nil,
                  let attachment = try? UNNotificationAttachment(identifier: "image", url: target) else { return }
            mutable.attachments = [attachment]
        }.resume()
    }

    open override func serviceExtensionTimeWillExpire() {
        if let handler, let content { handler(content) }
    }
}
#endif
