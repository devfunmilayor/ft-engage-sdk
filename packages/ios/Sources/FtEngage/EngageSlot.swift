#if canImport(UIKit)
import UIKit
#if canImport(SwiftUI)
import SwiftUI
#endif

/// A place in your own screen that the console fills with a banner or a carousel, the highest priority one first.
/// Empty takes no space. A message fetched earlier is drawn at once, also offline. The slot is reported so the
/// console can offer it.
///
///     stack.addArrangedSubview(EngageSlotView(engage, id: "home_top"))
@MainActor public final class EngageSlotView: UIView, InAppSurface {
    private let engage: FtEngage
    private let id: String
    private let screen: String?
    private let style: InAppStyle
    private let design: EngageDesign?
    private let onAction: EngageActionHandler?
    /// An `InAppAdaptiveCard`, or for a design saved without `adapt: 1` an inline `InAppOverlay`.
    private var card: UIView?
    private var adaptive: InAppAdaptiveCard? { card as? InAppAdaptiveCard }
    private var message: InAppMessage?
    private var key = ""
    private var drawnWidth: CGFloat = 0
    private var reportedWidth: CGFloat = 0
    private var empty: NSLayoutConstraint?
    private var cardConstraints: [NSLayoutConstraint] = []
    private var watcher: Timer?
    private var seen = false
    private var unsubscribe: (() -> Void)?
    /// Called when the height the slot needs may have changed.
    public var onResize: (() -> Void)?

    public init(_ engage: FtEngage, id: String, screen: String? = nil, style: InAppStyle = InAppStyle(), design: EngageDesign? = nil, onAction: EngageActionHandler? = nil) {
        self.engage = engage
        self.id = id
        self.screen = screen
        self.style = style
        self.design = design
        self.onAction = onAction
        super.init(frame: .zero)
        engageSensitive = true
        empty = heightAnchor.constraint(equalToConstant: 0)
        empty?.priority = .required - 1
        unsubscribe = engage.inApp?.onChange { [weak self] in Task { @MainActor in self?.fill() } }
        fill()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        unsubscribe?()
        watcher?.invalidate()
    }

    private var width: CGFloat { bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width }

    /// Nil for a design saved without `adapt: 1`: it is drawn as saved.
    private func look(_ d: InAppDesign) -> EngageLook? {
        let size = window?.bounds.size ?? UIScreen.main.bounds.size
        let traits = window?.traitCollection ?? traitCollection
        let env = EngageTheme.environment(size, traits, tint: window?.tintColor ?? tintColor, design: design, style: style)
        return resolveLook(d, env)
    }

    private func fill() {
        let next = engage.inApp?.slotMessage(id)
        let nextKey = next.map { "\($0.id) \($0.updatedAt?.timeIntervalSince1970 ?? 0) \(String(describing: $0.design))" } ?? ""
        guard nextKey != key else { return }
        key = nextKey
        message = next
        seen = false
        clear()
        if let next, let d = next.design {
            let runner = InAppRunner(message: next, engine: engage.inApp!, engage: engage, handler: onAction, legacyOpen: nil)
            runner.inline = true
            let look = self.look(d)
            let card: UIView
            if let look {
                runner.overlay = self
                let adaptive = InAppAdaptiveCard(design: d, look: look, runner: runner, inline: true)
                adaptive.onClose = { [runner] in runner.dismiss() }
                card = adaptive
            } else {
                card = InAppOverlay(design: d, look: InAppLook(style, d), runner: runner, inline: true)
            }
            card.translatesAutoresizingMaskIntoConstraints = false
            addSubview(card)
            self.card = card
            empty?.isActive = false
            cardConstraints = [
                card.topAnchor.constraint(equalTo: topAnchor), card.bottomAnchor.constraint(equalTo: bottomAnchor),
                card.leadingAnchor.constraint(equalTo: leadingAnchor), card.trailingAnchor.constraint(equalTo: trailingAnchor),
            ]
            NSLayoutConstraint.activate(cardConstraints)
            draw(look)
            watch()
        } else {
            empty?.isActive = true
        }
        reportedWidth = 0
        resized()
        setNeedsLayout()
    }

    private func draw(_ look: EngageLook?) {
        drawnWidth = width
        guard let card = adaptive, let look else { return }
        card.draw(look, width: width, traits: window?.traitCollection ?? traitCollection)
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(engageHex: look.colors.outline)?.cgColor
    }

    private func clear() {
        watcher?.invalidate()
        watcher = nil
        card?.removeFromSuperview()
        card = nil
    }

    private func resized() {
        invalidateIntrinsicContentSize()
        onResize?()
    }

    /// The height the slot needs at `width`.
    public func height(for width: CGFloat) -> CGFloat {
        guard let card, width > 0 else { return 0 }
        if abs(width - drawnWidth) > 0.5 { draw(adaptive?.look) }
        return card.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
    }

    override public var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: height(for: width)) }

    override public func layoutSubviews() {
        super.layoutSubviews()
        if card != nil, bounds.width > 0, abs(bounds.width - drawnWidth) > 0.5 {
            draw(adaptive?.look)
            resized()
        }
        report()
    }

    override public func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        guard let d = message?.design, card != nil, let next = look(d) else { return }
        draw(next)
        resized()
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else {
            watcher?.invalidate()
            watcher = nil
            return
        }
        let engage = self.engage
        Task {
            await engage.drawsInApp()
            await engage.inApp?.refresh()
        }
        EngageTheme.report(engage, window: window, design: design, style: style)
        fill()
        if let d = message?.design, let next = look(d) {
            draw(next)
            resized()
        }
        watch()
        report()
    }

    private func report() {
        guard window != nil, bounds.width > 0, abs(bounds.width - reportedWidth) > 0.5 else { return }
        reportedWidth = bounds.width
        let (engage, id, screen, size) = (engage, id, screen, bounds.size)
        Task { await engage.slotSeen(id, screen: screen, width: Double(size.width), height: size.height >= 1 ? Double(size.height) : nil) }
    }

    /// Counts the view once half of the card is inside the window.
    private func watch() {
        watcher?.invalidate()
        watcher = nil
        guard window != nil, card != nil, !seen else { return }
        watcher = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in Task { @MainActor in self?.checkSeen() } }
    }

    func checkSeen() {
        guard !seen, let window, let message, card != nil, !isHidden, bounds.height > 0 else { return }
        let inside = convert(bounds, to: window).intersection(window.bounds)
        guard !inside.isNull, inside.width * inside.height >= bounds.width * bounds.height * 0.5 else { return }
        seen = true
        watcher?.invalidate()
        watcher = nil
        engage.inApp?.slotShown(message)
    }

    func go(to page: Int) {
        adaptive?.go(to: page)
        resized()
    }

    /// The runner closed the message: the engine then says what fills the slot next.
    func remove() {}
}

#if canImport(SwiftUI)
/// A slot for SwiftUI: `EngageSlot(engage, id: "home_top")`. See `EngageSlotView`.
public struct EngageSlot: View {
    private let engage: FtEngage
    private let id: String
    private let screen: String?
    private let style: InAppStyle
    private let design: EngageDesign?
    private let onAction: EngageActionHandler?
    @State private var height: CGFloat = 0

    public init(_ engage: FtEngage, id: String, screen: String? = nil, style: InAppStyle = InAppStyle(), design: EngageDesign? = nil, onAction: EngageActionHandler? = nil) {
        self.engage = engage
        self.id = id
        self.screen = screen
        self.style = style
        self.design = design
        self.onAction = onAction
    }

    public var body: some View {
        Representable(slot: self, height: $height).frame(height: height)
    }

    private struct Representable: UIViewRepresentable {
        let slot: EngageSlot
        @Binding var height: CGFloat

        func makeUIView(context: Context) -> Host {
            Host(EngageSlotView(slot.engage, id: slot.id, screen: slot.screen, style: slot.style, design: slot.design, onAction: slot.onAction))
        }

        func updateUIView(_ host: Host, context: Context) {
            host.changed = { value in
                if abs(value - height) > 0.5 { DispatchQueue.main.async { height = value } }
            }
            host.setNeedsLayout()
        }
    }

    /// Holds the slot at the width SwiftUI gives and says the height it needs.
    private final class Host: UIView {
        private let slot: EngageSlotView
        var changed: (CGFloat) -> Void = { _ in }

        init(_ slot: EngageSlotView) {
            self.slot = slot
            super.init(frame: .zero)
            clipsToBounds = true
            addSubview(slot)
            slot.onResize = { [weak self] in self?.setNeedsLayout() }
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0 else { return }
            let needed = slot.height(for: bounds.width)
            slot.frame = CGRect(x: 0, y: 0, width: bounds.width, height: needed)
            slot.translatesAutoresizingMaskIntoConstraints = true
            changed(needed)
        }
    }
}
#endif
#endif
