#if canImport(UIKit)
import ObjectiveC
import UIKit

private var sensitiveKey: UInt8 = 0
private var engageInstance: FtEngage?
private var previousExceptionHandler: (@convention(c) (NSException) -> Void)?

public extension UIView {
    /// Keeps this view and everything inside it out of FT.Engage screen reading.
    var engageSensitive: Bool {
        get { (objc_getAssociatedObject(self, &sensitiveKey) as? Bool) ?? false }
        set { objc_setAssociatedObject(self, &sensitiveKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

@MainActor private let conversationMarks = NSHashTable<UIView>.weakObjects()

/// Put in by the messenger. While it is on screen, nothing in its view controller, or in anything presented over it,
/// is read as screen text and a tap there carries no words. Replay pictures are not changed.
public final class EngageConversationView: UIView {
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { conversationMarks.add(self) }
    }
}

@MainActor private func inConversation(_ view: UIView) -> Bool {
    let owners = conversationMarks.allObjects.filter { $0.window != nil }.compactMap { controller(of: $0)?.view }
    if owners.isEmpty { return false }
    if owners.contains(where: { view.isDescendant(of: $0) }) { return true }
    var presented = controller(of: view)
    while let under = presented?.presentingViewController {
        if owners.contains(where: { $0.isDescendant(of: under.view) }) { return true }
        presented = under
    }
    return false
}

@MainActor private func controller(of view: UIView) -> UIViewController? {
    var next: UIResponder? = view
    while let current = next {
        if let found = current as? UIViewController { return found }
        next = current.next
    }
    return nil
}

private let errorWords = try! NSRegularExpression(pattern: "\\b(error|failed|invalid|unable|wrong|declined|insufficient|try again|not found|denied|expired|incorrect|required|could not|cannot)\\b", options: .caseInsensitive)

private func looksLikeError(_ text: String) -> Bool {
    errorWords.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
}

/// Reads what is on screen in UIKit, in words. Field values are never read; with `strict`, the words of table and
/// collection cells are not either.
@MainActor public func readScreen(window: UIWindow? = nil, strict: Bool = false) -> ScreenContent {
    let key = window ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first
    var content = ScreenContent()
    guard let root = key else { return content }
    var top = root.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    if let view = top?.view, inConversation(view) { return content }
    if let alert = top as? UIAlertController {
        content.dialog = alert.title
        let message = [alert.title, alert.message].compactMap { $0 }.joined(separator: " ")
        if looksLikeError(message) { content.errors.append(ScreenError(placement: "dialog", message: message)) }
    }
    var visibleVC = top
    while let nav = visibleVC as? UINavigationController { visibleVC = nav.visibleViewController }
    while let tab = visibleVC as? UITabBarController { visibleVC = tab.selectedViewController }
    if let view = visibleVC?.view, inConversation(view) { return ScreenContent() }
    content.title = visibleVC?.navigationItem.title ?? visibleVC?.title
    let bounds = root.bounds
    func visit(_ view: UIView, inButton: Bool, inRow: Bool) {
        if view.isHidden || view.alpha < 0.01 || view.engageSensitive || inConversation(view) { return }
        guard view.convert(view.bounds, to: root).intersects(bounds) else { return }
        switch view {
        case let field as UITextField:
            let label = field.accessibilityLabel ?? field.placeholder ?? "Field"
            content.fields.append(ScreenField(label: label, filled: !(field.text ?? "").isEmpty))
            return
        case let text as UITextView where text.isEditable:
            content.fields.append(ScreenField(label: text.accessibilityLabel ?? "Text", filled: !text.text.isEmpty))
            return
        case let button as UIButton:
            if !inRow, let title = button.currentTitle ?? button.accessibilityLabel { content.buttons.append(title) }
            return
        case let label as UILabel:
            if let text = label.text, !inButton, !inRow {
                content.texts.append(text)
                if label.textColor == .systemRed && looksLikeError(text) { content.errors.append(ScreenError(placement: "inline", message: text)) }
            }
        case is UIImageView:
            content.images += 1
        case is UITableViewCell, is UICollectionViewCell:
            content.listItems += 1
        default:
            break
        }
        let row = inRow || (strict && (view is UITableViewCell || view is UICollectionViewCell))
        for sub in view.subviews { visit(sub, inButton: inButton || view is UIControl, inRow: row) }
    }
    if let view = visibleVC?.view { visit(view, inButton: false, inRow: false) }
    return content
}

/// The words a tap may report. Never what was typed, and never anything from a list row, which is customer data.
@MainActor func tapLabel(_ control: UIView?) -> String? {
    var node = control
    if let control, inConversation(control) { return nil }
    while let view = node {
        if view is UITextField || view is UITextView || view is UITableViewCell || view is UICollectionViewCell { return nil }
        node = view.superview
    }
    return (control as? UIButton)?.currentTitle ?? control?.accessibilityLabel
}

private func screenName(of vc: UIViewController) -> String? {
    let skip: [AnyClass] = [UINavigationController.self, UITabBarController.self, UIPageViewController.self, UISplitViewController.self, UIAlertController.self]
    if skip.contains(where: { vc.isKind(of: $0) }) { return nil }
    let name = String(describing: type(of: vc))
    if name.hasPrefix("UI") || name.hasPrefix("_") { return nil }
    return name
}

extension UIViewController {
    @objc func ftEngage_viewDidAppear(_ animated: Bool) {
        ftEngage_viewDidAppear(animated)
        if let engage = engageInstance, let name = screenName(of: self) {
            Task {
                await engage.screen(name)
                await FtEngageUIKit.frame(engage, .screen, delay: 0.35)
            }
        }
    }
}

private final class TapWatcher: NSObject, UIGestureRecognizerDelegate {
    @objc func tapped(_ g: UITapGestureRecognizer) {
        guard let window = g.view as? UIWindow, let engage = engageInstance else { return }
        let point = g.location(in: window)
        let hit = window.hitTest(point, with: nil)
        var node = hit
        var control: UIView?
        while let n = node, control == nil {
            if n is UIControl || n is UITableViewCell || n is UICollectionViewCell || !(n.gestureRecognizers ?? []).isEmpty { control = n }
            node = n.superview
        }
        let label = tapLabel(control)
        if let zone = secureZone(at: point, in: window, label: label) {
            guard let width = engage.frameWidth, window.bounds.width > 0 else { return }
            let scale = width / window.bounds.width
            let area = zone.applying(CGAffineTransform(scaleX: scale, y: scale))
            Task { await engage.zoneTap(x: Int(area.minX), y: Int(area.minY), width: Int(area.width), height: Int(area.height)) }
            return
        }
        let shown = framePoint(point, in: window, engage)
        let dead = control == nil
        let x = point.x / max(1, window.bounds.width)
        let y = point.y / max(1, window.bounds.height)
        let size = window.bounds.size
        Task {
            if let shown { await engage.touched(x: shown.x, y: shown.y, dead: dead) }
            await engage.tap(x: x, y: y, label: label, dead: dead, width: size.width, height: size.height)
        }
    }

    private var began = (point: CGPoint.zero, at: Date())

    @objc func panned(_ g: UIPanGestureRecognizer) {
        guard let window = g.view as? UIWindow, let engage = engageInstance else { return }
        if g.state == .began {
            let moved = g.translation(in: window)
            let now = g.location(in: window)
            began = (CGPoint(x: now.x - moved.x, y: now.y - moved.y), Date())
        }
        guard g.state == .ended,
              secureZone(at: began.point, in: window, label: nil)?.contains(began.point) != true,
              secureZone(at: g.location(in: window), in: window, label: nil)?.contains(g.location(in: window)) != true,
              let from = framePoint(began.point, in: window, engage),
              let to = framePoint(g.location(in: window), in: window, engage) else { return }
        let millis = Int(Date().timeIntervalSince(began.at) * 1000)
        Task {
            await engage.touched(x: from.x, y: from.y, toX: to.x, toY: to.y, millis: millis)
            await FtEngageUIKit.frame(engage, .change, delay: 0.4)
        }
    }

    private func framePoint(_ point: CGPoint, in window: UIWindow, _ engage: FtEngage) -> (x: Int, y: Int)? {
        guard let width = engage.frameWidth, window.bounds.width > 0 else { return nil }
        let scale = width / window.bounds.width
        return (Int(point.x * scale), Int(point.y * scale))
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Turns on automatic tracking for a UIKit app: screens as view controllers appear, what is on screen, taps and crashes.
@MainActor public enum FtEngageUIKit {
    private static var timer: Timer?
    private static let watcher = TapWatcher()

    public static func start(_ engage: FtEngage, readEvery seconds: TimeInterval = 1.5) {
        guard engageInstance == nil else { return }
        engageInstance = engage
        Task { await engage.reportAppleSearchAds() }
        Task { await engage.refreshScreenRules() }
        if let original = class_getInstanceMethod(UIViewController.self, #selector(UIViewController.viewDidAppear(_:))),
           let swizzled = class_getInstanceMethod(UIViewController.self, #selector(UIViewController.ftEngage_viewDidAppear(_:))) {
            method_exchangeImplementations(original, swizzled)
        }
        previousExceptionHandler = NSGetUncaughtExceptionHandler()
        NSSetUncaughtExceptionHandler { exception in
            engageInstance?.recordCrash(type: exception.name.rawValue, message: exception.reason ?? exception.name.rawValue, stack: exception.callStackSymbols)
            previousExceptionHandler?(exception)
        }
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { _ in
            Task { @MainActor in
                let content = readScreen(strict: await engage.strictMasking)
                switch await engage.content(content) {
                case .error(let message): await FtEngageUIKit.frame(engage, .error, error: message)
                case .changed: await FtEngageUIKit.frame(engage, .change)
                case .none: break
                }
            }
        }
        for scene in UIApplication.shared.connectedScenes {
            for window in (scene as? UIWindowScene)?.windows ?? [] {
                let tap = UITapGestureRecognizer(target: watcher, action: #selector(TapWatcher.tapped(_:)))
                tap.cancelsTouchesInView = false
                tap.delegate = watcher
                window.addGestureRecognizer(tap)
                let pan = UIPanGestureRecognizer(target: watcher, action: #selector(TapWatcher.panned(_:)))
                pan.cancelsTouchesInView = false
                pan.delegate = watcher
                window.addGestureRecognizer(pan)
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task {
                await engage.mark("bg")
                await engage.flush(force: true)
            }
        }
    }

    /// Call from `scene(_:openURLContexts:)` or `application(_:open:)` with the link that opened the app.
    static func frame(_ engage: FtEngage, _ why: FrameReason, error: String? = nil, delay: TimeInterval = 0) async {
        guard let config = engage.frameConfig, await engage.recordingFrames else { return }
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        guard let shot = await FrameCapture.take(config, showAmounts: await engage.showAmounts) else { return }
        await engage.frameTaken(shot, why: why, error: error)
    }

    public static func opened(_ url: URL) {
        if let engage = engageInstance { Task { await engage.opened(from: url) } }
    }
}
#endif
