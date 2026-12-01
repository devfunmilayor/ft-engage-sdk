#if canImport(UIKit)
import UIKit
#if canImport(SwiftUI)
import SwiftUI
#endif

/// Colours and shape for in-app messages.
public struct InAppStyle: Sendable {
    public var accent: UIColor
    public var background: UIColor
    public var text: UIColor
    public var radius: CGFloat
    public init(accent: UIColor = UIColor(red: 0.36, green: 0.36, blue: 0.96, alpha: 1), background: UIColor = .systemBackground, text: UIColor = .label, radius: CGFloat = 16) {
        self.accent = accent
        self.background = background
        self.text = text
        self.radius = radius
    }
}

/// Draws in-app messages built in the console over your app, in UIKit or SwiftUI.
@MainActor public enum FtEngageInApp {
    private static var stop: (() -> Void)?
    private static var observer: NSObjectProtocol?
    private static weak var overlay: UIView?

    /// Starts drawing messages for `engage`. Call once, after `FtEngageUIKit.start`.
    public static func attach(_ engage: FtEngage, style: InAppStyle = InAppStyle(), open: (@MainActor (URL) -> Void)? = nil) {
        guard let engine = engage.inApp else { return }
        let open: @MainActor (URL) -> Void = open ?? { UIApplication.shared.open($0) }
        stop?()
        stop = engine.subscribe { message in
            Task { @MainActor in present(message, engine: engine, style: style, open: open) }
        }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { await engine.refresh() }
        }
        Task { await engine.refresh(force: true) }
    }

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first
    }

    private static func present(_ m: InAppMessage, engine: InAppEngine, style: InAppStyle, open: @escaping @MainActor (URL) -> Void) {
        guard let window = keyWindow() else { return }
        overlay?.removeFromSuperview()
        let host = InAppOverlay(message: m, style: style) { how in
            overlay?.removeFromSuperview()
            if how == .clicked {
                engine.clicked(m)
                if let raw = m.actionUrl, let url = URL(string: raw), !["javascript", "data"].contains(url.scheme?.lowercased() ?? "") { open(url) }
            } else {
                engine.dismissed(m)
            }
        }
        host.engageSensitive = true
        host.frame = window.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host)
        overlay = host
        host.animateIn()
        engine.shown(m)
    }
}

private enum InAppAction { case clicked, dismissed }

private final class InAppOverlay: UIView {
    private let message: InAppMessage
    private let act: (InAppAction) -> Void
    private let card = UIView()

    init(message: InAppMessage, style: InAppStyle, act: @escaping (InAppAction) -> Void) {
        self.message = message
        self.act = act
        super.init(frame: .zero)
        backgroundColor = message.layout == .modal ? UIColor.black.withAlphaComponent(0.45) : .clear
        accessibilityViewIsModal = message.layout == .modal
        card.backgroundColor = style.background
        card.layer.cornerRadius = style.radius
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.25
        card.layer.shadowRadius = 24
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        for part in message.parts { if let view = view(for: part, style) { stack.addArrangedSubview(view) } }
        let close = UIButton(type: .system)
        close.setTitle("×", for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 24)
        close.tintColor = style.text.withAlphaComponent(0.6)
        close.accessibilityLabel = "Close"
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addAction(UIAction { [weak self] _ in self?.act(.dismissed) }, for: .touchUpInside)
        card.addSubview(close)
        let guide = safeAreaLayoutGuide
        var constraints = [
            card.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -16),
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -40),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
            close.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            close.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
        ]
        let wide = card.widthAnchor.constraint(equalTo: guide.widthAnchor, constant: -32)
        wide.priority = .defaultHigh
        constraints.append(wide)
        switch message.position {
        case .top: constraints.append(card.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12))
        case .center: constraints.append(card.centerYAnchor.constraint(equalTo: centerYAnchor))
        case .bottom: constraints.append(card.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12))
        }
        NSLayoutConstraint.activate(constraints)
    }

    required init?(coder: NSCoder) { nil }

    private func view(for part: InAppPart, _ style: InAppStyle) -> UIView? {
        switch part {
        case .image:
            guard let url = message.imageUrl else { return nil }
            let image = UIImageView()
            image.contentMode = .scaleAspectFill
            image.clipsToBounds = true
            image.layer.cornerRadius = max(0, style.radius - 6)
            image.heightAnchor.constraint(equalToConstant: 160).isActive = true
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let data, let picture = UIImage(data: data) else { return }
                DispatchQueue.main.async { image.image = picture }
            }.resume()
            return image
        case .title:
            let label = UILabel()
            label.text = message.title
            label.font = .preferredFont(forTextStyle: .headline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = style.text
            label.numberOfLines = 0
            label.accessibilityTraits = .header
            return label
        case .body:
            let label = UILabel()
            label.text = message.body
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = style.text.withAlphaComponent(0.85)
            label.numberOfLines = 0
            return label
        case .button:
            guard let title = message.buttonLabel else { return nil }
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
            button.setTitleColor(.white, for: .normal)
            button.backgroundColor = style.accent
            button.layer.cornerRadius = 10
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.addAction(UIAction { [weak self] _ in self?.act(.clicked) }, for: .touchUpInside)
            return button
        }
    }

    func animateIn() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        alpha = 0
        card.transform = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.98, y: 0.98)
        UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut) {
            self.alpha = 1
            self.card.transform = .identity
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if message.layout == .banner, hit === self { return nil }
        return hit
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if message.layout == .modal, let touch = touches.first, !card.frame.contains(touch.location(in: self)) { act(.dismissed) }
    }
}

#if canImport(SwiftUI)
public extension View {
    /// Draws FT.Engage in-app messages over this view.
    func engageInApp(_ engage: FtEngage, style: InAppStyle = InAppStyle()) -> some View {
        onAppear { FtEngageInApp.attach(engage, style: style) }
    }
}
#endif
#endif
