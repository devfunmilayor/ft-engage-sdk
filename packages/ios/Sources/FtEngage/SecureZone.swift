#if canImport(UIKit)
import UIKit

private var secureKey: UInt8 = 0
private var visibleKey: UInt8 = 0

public extension UIView {
    /// Shows amounts inside this view in recordings. Passwords, card, account and identity numbers, email and phone
    /// stay covered.
    var engageVisible: Bool {
        get { (objc_getAssociatedObject(self, &visibleKey) as? Bool) ?? false }
        set { objc_setAssociatedObject(self, &visibleKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// Marks a custom PIN pad or other secret keyboard. Recordings cover it as a whole and keep touches on it as
    /// the area only, never a key or a position.
    var engageSecureEntry: Bool {
        get { (objc_getAssociatedObject(self, &secureKey) as? Bool) ?? false }
        set { objc_setAssociatedObject(self, &secureKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

/// A password, one-time code or card field.
@MainActor func secretEntryField(_ view: UIView) -> Bool {
    guard let traits = view as? UITextInputTraits, view is UITextField || view is UITextView else { return false }
    if traits.isSecureTextEntry ?? false { return true }
    if let content = traits.textContentType ?? nil, [.password, .newPassword, .oneTimeCode, .creditCardNumber].contains(content) { return true }
    let field = view as? UITextField
    return secretEntry([field?.placeholder, view.accessibilityLabel].compactMap { $0 }.joined(separator: " "))
}

@MainActor private func shownText(_ view: UIView) -> String? {
    guard !view.isHidden, view.alpha > 0.01 else { return nil }
    if let label = view as? UILabel { return label.text }
    if let button = view as? UIButton { return button.currentTitle }
    return nil
}

/// The smallest box that holds a number pad: nine or more different single-digit keys and no larger numbers.
@MainActor func keypad(in view: UIView) -> UIView? {
    guard !view.isHidden else { return nil }
    for sub in view.subviews { if let found = keypad(in: sub) { return found } }
    var keys = Set<String>()
    var numbers = false
    func visit(_ v: UIView) {
        guard !v.isHidden else { return }
        if let text = shownText(v)?.trimmingCharacters(in: .whitespaces), !text.isEmpty, text.allSatisfy(\.isNumber) {
            if text.count == 1 { keys.insert(text) } else { numbers = true }
        }
        if !(v is UIControl) { v.subviews.forEach(visit) }
    }
    visit(view)
    return !(view is UIControl) && !numbers && keys.count >= 9 ? view : nil
}

/// The secret area a touch at `point` belongs to, in window points, or nil when its position may be kept. On a
/// secret screen whose keys cannot be found, only a button with a word on it keeps its position.
@MainActor func secureZone(at point: CGPoint, in window: UIWindow, label: String?) -> CGRect? {
    var node = window.hitTest(point, with: nil)
    while let n = node {
        if n.engageSensitive || n.engageSecureEntry || secretEntryField(n) { return n.convert(n.bounds, to: window) }
        node = n.superview
    }
    var secret = false
    var typed = false
    var marked: CGRect?
    func visit(_ view: UIView) {
        guard !view.isHidden, view.alpha > 0.01 else { return }
        let frame = view.convert(view.bounds, to: window)
        if view.engageSensitive || view.engageSecureEntry {
            if frame.contains(point) { marked = frame }
            typed = true
            return
        }
        if secretEntryField(view) {
            typed = true
            if frame.contains(point) { marked = frame }
        }
        if let text = shownText(view), secretText(text) { secret = true }
        view.subviews.forEach(visit)
    }
    window.subviews.forEach(visit)
    if let marked { return marked }
    if let pad = keypad(in: window) {
        let area = pad.convert(pad.bounds, to: window)
        if area.contains(point) { return area }
    }
    if typed || !secret { return nil }
    if let label, label.range(of: "\\p{L}{2,}", options: .regularExpression) != nil { return nil }
    return CGRect(x: 0, y: window.bounds.height * 0.4, width: window.bounds.width, height: window.bounds.height * 0.6)
}
#endif
