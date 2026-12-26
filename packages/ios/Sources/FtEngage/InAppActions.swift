#if canImport(UIKit)
import UIKit
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Offered every action that leaves the message (`openScreen`, `openUrl`, `deepLink`, `openChat`, `pushPermission`).
/// Return true when you handled it; the SDK then does nothing more. `close`, `page`, `copy` and `track` are the
/// SDK's own.
public typealias EngageActionHandler = @MainActor (EngageAction) -> Bool

/// Does what a message's buttons, hotspots and blocks ask, and counts clicks and dismissals once.
@MainActor final class InAppRunner {
    let message: InAppMessage
    let engine: InAppEngine
    let engage: FtEngage
    let handler: EngageActionHandler?
    let legacyOpen: (@MainActor (URL) -> Void)?
    weak var overlay: (any InAppSurface)?
    /// In a slot: the message stays when the person goes somewhere, and only closing hides it.
    var inline = false
    /// Cards from before version 2: their one button always counts as a click and closes, even without a link.
    let plain: Bool
    private var counted = false
    private var finished = false

    init(message: InAppMessage, engine: InAppEngine, engage: FtEngage, handler: EngageActionHandler?, legacyOpen: (@MainActor (URL) -> Void)?, plain: Bool = false) {
        self.plain = plain
        self.message = message
        self.engine = engine
        self.engage = engage
        self.handler = handler
        self.legacyOpen = legacyOpen
    }

    /// Runs a button's or hotspot's actions in order, then counts the click and closes the message when they took the
    /// person somewhere or asked to close it.
    func run(_ actions: [EngageAction], label: String? = nil) {
        guard !finished else { return }
        var navigated = false, closes = false, clicks = plain
        for action in actions {
            switch action {
            case .close: closes = true
            case .page(let i): overlay?.go(to: i)
            case .copy(let text):
                copy(text)
                clicks = true
            case .track(let event):
                engine.event(event, message)
                clicks = true
            case .pushPermission:
                clicks = true
                if handler?(action) != true { askForPush() }
            case .openScreen, .openChat:
                clicks = true
                navigated = true
                _ = handler?(action)
            case .openUrl(let url), .deepLink(let url):
                clicks = true
                navigated = true
                if handler?(action) != true { open(url) }
            }
        }
        if clicks { count(label) }
        if (navigated && !inline) || closes || plain { close() }
    }

    /// Something the person did that counts as a click but keeps the message open, such as a rating.
    func interacted(_ event: String? = nil, _ props: [String: String] = [:]) {
        if let event { engine.event(event, message, props) }
        count(nil)
    }

    private func count(_ label: String?) {
        guard !counted else { return }
        counted = true
        if inline { engine.slotTapped(message, button: label) } else { engine.clicked(message, closing: false) }
    }

    /// The person closed the message without using it.
    func dismiss() { close() }

    private func close() {
        guard !finished else { return }
        finished = true
        if inline {
            engine.slotClosed(message, tapped: counted)
        } else if counted {
            engine.released(message)
        } else {
            engine.dismissed(message)
        }
        overlay?.remove()
    }

    /// Where copied codes go. Tests replace it; apps never need to.
    static var clipboard: @MainActor (String) -> Void = { UIPasteboard.general.string = $0 }

    private func copy(_ text: String) {
        Self.clipboard(text)
        UIAccessibility.post(notification: .announcement, argument: "Copied")
    }

    private func open(_ url: URL) {
        guard EngageAction.safe(url) else { return }
        if let legacyOpen { legacyOpen(url) } else { UIApplication.shared.open(url) }
    }

    private func askForPush() {
        #if canImport(UserNotifications)
        let engage = self.engage
        Task { _ = await FtEngagePush.requestPermission(engage) }
        #endif
    }
}
#endif
