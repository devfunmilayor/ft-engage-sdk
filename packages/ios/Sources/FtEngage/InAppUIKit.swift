#if canImport(UIKit)
import UIKit
#if canImport(SwiftUI)
import SwiftUI
#endif

/// Colours and shape for in-app messages. A message can set its own on top of these in the console.
public struct InAppStyle: Sendable {
    public var accent: UIColor
    public var background: UIColor
    public var text: UIColor
    public var radius: CGFloat
    public var buttonText: UIColor
    public init(accent: UIColor = UIColor(red: 0.36, green: 0.36, blue: 0.96, alpha: 1), background: UIColor = .systemBackground, text: UIColor = .label, radius: CGFloat = 16, buttonText: UIColor = .white) {
        self.accent = accent
        self.background = background
        self.text = text
        self.radius = radius
        self.buttonText = buttonText
    }
}

/// Draws in-app messages built in the console over your app, in UIKit or SwiftUI.
@MainActor public enum FtEngageInApp {
    private static var stop: (() -> Void)?
    private static var observer: NSObjectProtocol?
    static weak var overlay: InAppOverlay?
    static weak var adaptiveOverlay: InAppAdaptiveOverlay?
    private static var overlayFor: String?
    private static var custom: (message: InAppMessage, engine: InAppEngine, timeout: DispatchWorkItem)?

    /// Starts drawing messages for `engage`. Call once, after `FtEngageUIKit.start`.
    ///
    /// - Parameters:
    ///   - onAction: offered every action that leaves the message (open a screen, a link, the chat, ask for push).
    ///     Return true when you handled it. Without it, web and app links open with the system and the rest is ignored.
    ///   - onCustom: draws messages whose layout is `custom`. Call `customClicked()` or `customDismissed()` when
    ///     the person uses or closes yours, so the console counts it. Without it, the message is drawn as a card.
    ///   - open: the older way to open links; use `onAction`.
    ///   - design: what messages designed to match your app cannot read for themselves; see `EngageDesign`.
    public static func attach(
        _ engage: FtEngage,
        style: InAppStyle = InAppStyle(),
        open: (@MainActor (URL) -> Void)? = nil,
        onAction: EngageActionHandler? = nil,
        onCustom: (@MainActor ([String: Any]) -> Void)? = nil,
        design: EngageDesign? = nil
    ) {
        guard let engine = engage.inApp else { return }
        stop?()
        let drawing = engine.subscribe { message in
            Task { @MainActor in present(message, engage: engage, engine: engine, style: style, open: open, onAction: onAction, onCustom: onCustom, mapped: design) }
        }
        let withdrawing = engine.onWithdraw { message in
            Task { @MainActor in withdraw(message.id) }
        }
        stop = { drawing(); withdrawing() }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { await engine.refresh() }
            Task { @MainActor in EngageTheme.report(engage, window: keyWindow(), design: design, style: style) }
        }
        Task {
            await engage.drawsInApp()
            await engine.refresh(force: true)
        }
        // Once the app has set its tint and appearance.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { EngageTheme.report(engage, window: keyWindow(), design: design, style: style) }
    }

    /// The person used the custom message you drew.
    public static func customClicked() { finishCustom(clicked: true) }
    /// The person closed the custom message you drew.
    public static func customDismissed() { finishCustom(clicked: false) }

    private static func finishCustom(clicked: Bool) {
        guard let c = custom else { return }
        custom = nil
        c.timeout.cancel()
        if clicked { c.engine.clicked(c.message) } else { c.engine.dismissed(c.message) }
    }

    /// Takes a message down without counting it as closed: the person reached a marked screen.
    static func withdraw(_ id: String) {
        guard overlayFor == id else { return }
        overlayFor = nil
        overlay?.removeFromSuperview()
        adaptiveOverlay?.removeFromSuperview()
    }

    static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first
    }

    /// The design to draw: the version 2 one, or a card made from the plain fields older messages have.
    static func design(for m: InAppMessage) -> InAppDesign {
        if let d = m.design { return d }
        var blocks: [InAppBlock] = []
        for part in m.parts {
            switch part {
            case .image: if let url = m.imageUrl { blocks.append(.image(url: url, alt: nil, aspect: .wide, hotspots: [])) }
            case .title: blocks.append(.heading(m.title))
            case .body: blocks.append(.text(m.body))
            case .button:
                guard let label = m.buttonLabel else { break }
                let action: EngageAction = m.actionUrl.flatMap(URL.init(string:)).map { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? .openUrl($0) : .deepLink($0) } ?? .close
                blocks.append(.button(label: label, style: .primary, actions: [action]))
            }
        }
        return InAppDesign(layout: m.layout == .banner ? .banner : .modal, position: m.position, pages: [blocks], style: InAppDesignStyle(), customJSON: nil)
    }

    static func present(
        _ m: InAppMessage, engage: FtEngage, engine: InAppEngine, style: InAppStyle,
        open: (@MainActor (URL) -> Void)?, onAction: EngageActionHandler?, onCustom: (@MainActor ([String: Any]) -> Void)?,
        window target: UIWindow? = nil, mapped: EngageDesign? = nil
    ) {
        let design = design(for: m)
        if design.layout == .custom, let onCustom, let payload = design.custom {
            engine.shown(m)
            let timeout = DispatchWorkItem { Task { @MainActor in finishCustom(clicked: false) } }
            custom = (m, engine, timeout)
            DispatchQueue.main.asyncAfter(deadline: .now() + 600, execute: timeout)
            onCustom(design.size.map { payload.merging(["engageSize": $0]) { own, _ in own } } ?? payload)
            return
        }
        guard let window = target ?? keyWindow() else { return }
        overlay?.removeFromSuperview()
        adaptiveOverlay?.removeFromSuperview()
        overlayFor = m.id
        let runner = InAppRunner(message: m, engine: engine, engage: engage, handler: onAction, legacyOpen: open, plain: m.design == nil)
        if let host = InAppAdaptiveOverlay(design: design, window: window, mapped: mapped, style: style, runner: runner) {
            host.engageSensitive = true
            host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.addSubview(host)
            adaptiveOverlay = host
            host.animateIn()
            engine.shown(m)
            return
        }
        let host = InAppOverlay(design: design, look: InAppLook(style, design), runner: runner)
        host.engageSensitive = true
        host.frame = window.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host)
        overlay = host
        host.animateIn()
        engine.shown(m)
    }
}

/// The message on screen: a dimmed backdrop (except for banners) and a card, sheet, full screen or carousel.
/// With `inline` it is the card alone, in a slot inside your own screen.
@MainActor final class InAppOverlay: UIView, UIScrollViewDelegate, InAppSurface {
    let design: InAppDesign
    private let look: InAppLook
    private let runner: InAppRunner
    private let inline: Bool
    private let card = UIView()
    private var closeButton: UIButton?
    private var closeDisc: UIView?
    let pager = UIScrollView()
    let dots = UIPageControl()
    private var pageViews: [UIView] = []
    private var usualPlace: [NSLayoutConstraint] = []
    private var sizedPlace: [NSLayoutConstraint] = []
    private var sidePins: [(NSLayoutConstraint, CGFloat)] = []
    private var sizedFor: CGSize = .zero
    private var sizing: Bool { design.size != nil && !inline }
    private var layout: InAppDesign.Layout { design.layout == .custom ? .modal : design.layout }
    private var dimmed: Bool { layout != .banner }
    private var startsWithImage: Bool {
        if case .image = design.pages.first?.first { return true }
        return false
    }

    init(design: InAppDesign, look: InAppLook, runner: InAppRunner, inline: Bool = false) {
        self.design = design
        self.look = look
        self.runner = runner
        self.inline = inline
        super.init(frame: .zero)
        runner.overlay = self
        backgroundColor = dimmed && !inline ? UIColor.black.withAlphaComponent(look.overlay) : .clear
        accessibilityViewIsModal = dimmed && !inline
        card.backgroundColor = look.background
        card.layer.cornerRadius = layout == .fullscreen ? 0 : look.radius
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = dimmed || inline ? 0 : 0.25
        card.layer.borderWidth = inline ? 1 : 0
        card.layer.shadowRadius = 24
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        place(layout == .carousel || design.pages.count > 1 ? carousel() : page(0))
        if look.closeButton { addClose() }
        position()
        if !inline { UIAccessibility.post(notification: .screenChanged, argument: card) }
    }

    required init?(coder: NSCoder) { nil }

    private func page(_ index: Int) -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = layout == .image ? 0 : 10
        for (i, block) in design.pages[index].enumerated() {
            let own = design.blockLayout(index, i)
            let made = InAppBlocks.view(block, look, runner, font: own.font)
            if let gap = InAppSizedBlock.gap(own.box) {
                if let previous = stack.arrangedSubviews.last {
                    stack.setCustomSpacing(gap, after: previous)
                } else {
                    let space = UIView()
                    space.heightAnchor.constraint(equalToConstant: gap).isActive = true
                    stack.addArrangedSubview(space)
                    stack.setCustomSpacing(0, after: space)
                }
            }
            stack.addArrangedSubview(InAppSizedBlock.holding(made, block, own.box, align: own.align ?? (layout == .banner ? .start : .center)))
        }
        return stack
    }

    private func carousel() -> UIView {
        let box = UIStackView()
        box.axis = .vertical
        box.spacing = 8
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.delegate = self
        let row = UIStackView(arrangedSubviews: design.pages.indices.map { page($0) })
        row.axis = .horizontal
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        pager.addSubview(row)
        pageViews = row.arrangedSubviews
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: pager.contentLayoutGuide.topAnchor), row.bottomAnchor.constraint(equalTo: pager.contentLayoutGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: pager.contentLayoutGuide.leadingAnchor), row.trailingAnchor.constraint(equalTo: pager.contentLayoutGuide.trailingAnchor),
            row.heightAnchor.constraint(equalTo: pager.frameLayoutGuide.heightAnchor), pager.heightAnchor.constraint(equalTo: row.heightAnchor),
        ])
        for v in pageViews { v.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor).isActive = true }
        dots.numberOfPages = design.pages.count
        dots.currentPageIndicatorTintColor = look.accent
        dots.pageIndicatorTintColor = look.text.withAlphaComponent(0.25)
        dots.isUserInteractionEnabled = false
        dots.accessibilityLabel = "Page"
        box.addArrangedSubview(pager)
        box.addArrangedSubview(dots)
        return box
    }

    private func place(_ content: UIView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        let inset: CGFloat = layout == .image ? 0 : 20
        let top: CGFloat = layout == .image ? 0 : (layout == .sheet ? 28 : (look.closeButton && layout != .banner && !startsWithImage ? 48 : 20))
        let trailing: CGFloat = layout == .banner && look.closeButton ? 44 : inset
        if layout == .sheet { addHandle() }
        if layout == .image { card.clipsToBounds = true }
        if layout == .fullscreen {
            let scroll = UIScrollView()
            scroll.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(scroll)
            scroll.addSubview(content)
            let g = safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: card.topAnchor), scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 64), content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -32),
                content.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 24), content.widthAnchor.constraint(equalTo: g.widthAnchor, constant: -48),
            ])
            return
        }
        let content = sizing ? scrolled(content) : content
        card.addSubview(content)
        let bottom = layout == .sheet
            ? content.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -12)
            : content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: layout == .image ? 0 : -20)
        let leading = content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: inset)
        let end = content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -trailing)
        sidePins = [(leading, 1), (end, -1)]
        NSLayoutConstraint.activate([content.topAnchor.constraint(equalTo: card.topAnchor, constant: top), leading, end, bottom])
    }

    /// A sized card scrolls its content, so nothing is clipped and the close button stays put.
    private func scrolled(_ content: UIView) -> UIView {
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = false
        scroll.addSubview(content)
        let fit = scroll.frameLayoutGuide.heightAnchor.constraint(equalTo: scroll.contentLayoutGuide.heightAnchor)
        fit.priority = .defaultHigh - 1
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor), content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor), fit,
        ])
        return scroll
    }

    private func applySize() {
        guard sizing, layout != .fullscreen, bounds.size != sizedFor, let size = design.size else { return }
        sizedFor = bounds.size
        NSLayoutConstraint.deactivate(sizedPlace)
        guard let f = size.on(self, layout: layout.rawValue) else {
            NSLayoutConstraint.activate(usualPlace)
            return
        }
        NSLayoutConstraint.deactivate(usualPlace)
        sizedPlace = sizedConstraints(f, card: card, host: self, position: design.position ?? (layout == .banner ? .top : .center), sheet: layout == .sheet)
        NSLayoutConstraint.activate(sizedPlace)
        if let radius = f.radius { card.layer.cornerRadius = CGFloat(radius) }
        if let padding = f.padding { for (pin, sign) in sidePins { pin.constant = sign * CGFloat(padding) } }
        InAppImageBlock.show(in: card, fit: f.fit, aspect: f.aspect)
    }

    private func addHandle() {
        let handle = UIView()
        handle.backgroundColor = look.text.withAlphaComponent(0.25)
        handle.layer.cornerRadius = 2
        handle.isAccessibilityElement = false
        handle.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(handle)
        NSLayoutConstraint.activate([handle.topAnchor.constraint(equalTo: card.topAnchor, constant: 8), handle.centerXAnchor.constraint(equalTo: card.centerXAnchor), handle.widthAnchor.constraint(equalToConstant: 36), handle.heightAnchor.constraint(equalToConstant: 4)])
    }

    private func addClose() {
        let close = UIButton(type: .system)
        close.accessibilityLabel = "Close"
        close.translatesAutoresizingMaskIntoConstraints = false
        let disc = UIView()
        disc.layer.cornerRadius = 15
        disc.isUserInteractionEnabled = false
        disc.translatesAutoresizingMaskIntoConstraints = false
        close.insertSubview(disc, at: 0)
        close.addAction(UIAction { [weak self] _ in self?.runner.dismiss() }, for: .touchUpInside)
        addSubview(close)
        closeButton = close
        closeDisc = disc
        let full = layout == .fullscreen
        let onPicture = startsWithImage && !full && layout != .banner && layout != .image
        NSLayoutConstraint.activate([
            disc.centerXAnchor.constraint(equalTo: close.centerXAnchor), disc.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            disc.widthAnchor.constraint(equalToConstant: 30), disc.heightAnchor.constraint(equalToConstant: 30),
            close.widthAnchor.constraint(equalToConstant: 44), close.heightAnchor.constraint(equalToConstant: 44),
            close.topAnchor.constraint(equalTo: full ? safeAreaLayoutGuide.topAnchor : card.topAnchor, constant: full ? 4 : (onPicture ? 24 : 0)),
            close.trailingAnchor.constraint(equalTo: full ? safeAreaLayoutGuide.trailingAnchor : card.trailingAnchor, constant: full ? -8 : (onPicture ? -24 : 0)),
        ])
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if inline { setNeedsLayout() }
    }

    /// The close button is drawn from the card's colour as the screen resolves it now (light or dark), so it stays
    /// readable; over a picture it is white on a dark disc.
    override func layoutSubviews() {
        super.layoutSubviews()
        applySize()
        // A layer's colour does not follow light and dark by itself.
        if inline { card.layer.borderColor = look.text.withAlphaComponent(0.16).resolvedColor(with: traitCollection).cgColor }
        guard let close = closeButton, let disc = closeDisc else { return }
        let ink: UIColor
        if startsWithImage && layout != .fullscreen && layout != .banner {
            ink = .white
            disc.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        } else {
            let bg = look.background.resolvedColor(with: traitCollection)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            bg.getRed(&r, green: &g, blue: &b, alpha: &a)
            let light = 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.5
            ink = light ? UIColor(white: 0.15, alpha: 1) : UIColor(white: 0.95, alpha: 1)
            disc.backgroundColor = (light ? UIColor.black : UIColor.white).withAlphaComponent(0.08)
        }
        let glyph = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold))?.withTintColor(ink, renderingMode: .alwaysOriginal)
        if close.image(for: .normal) !== glyph { close.setImage(glyph, for: .normal) }
    }

    private func position() {
        if inline {
            NSLayoutConstraint.activate([card.topAnchor.constraint(equalTo: topAnchor), card.bottomAnchor.constraint(equalTo: bottomAnchor), card.leadingAnchor.constraint(equalTo: leadingAnchor), card.trailingAnchor.constraint(equalTo: trailingAnchor)])
            return
        }
        let guide = safeAreaLayoutGuide
        if layout == .fullscreen {
            NSLayoutConstraint.activate([card.topAnchor.constraint(equalTo: topAnchor), card.bottomAnchor.constraint(equalTo: bottomAnchor), card.leadingAnchor.constraint(equalTo: leadingAnchor), card.trailingAnchor.constraint(equalTo: trailingAnchor)])
            return
        }
        if layout == .sheet {
            card.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            usualPlace = [card.leadingAnchor.constraint(equalTo: leadingAnchor), card.trailingAnchor.constraint(equalTo: trailingAnchor), card.bottomAnchor.constraint(equalTo: bottomAnchor)]
            NSLayoutConstraint.activate(usualPlace)
            return
        }
        var constraints = [
            card.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -16),
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ]
        let wide = card.widthAnchor.constraint(equalTo: guide.widthAnchor, constant: -32)
        wide.priority = .defaultHigh
        constraints.append(wide)
        switch design.position ?? (layout == .banner ? .top : .center) {
        case .top: constraints.append(card.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12))
        case .center: constraints.append(card.centerYAnchor.constraint(equalTo: centerYAnchor))
        case .bottom: constraints.append(card.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12))
        }
        usualPlace = constraints
        NSLayoutConstraint.activate(constraints)
    }

    func go(to page: Int) {
        guard !pageViews.isEmpty else { return }
        let i = min(max(0, page), pageViews.count - 1)
        layoutIfNeeded()
        let target = CGPoint(x: CGFloat(i) * pager.bounds.width, y: 0)
        if UIAccessibility.isReduceMotionEnabled {
            pager.contentOffset = target
        } else {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) { self.pager.contentOffset = target }
        }
        dots.currentPage = i
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        dots.currentPage = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
    }

    func animateIn() {
        guard look.animation != "none" else { return }
        alpha = 0
        switch look.animation {
        case "slide": card.transform = CGAffineTransform(translationX: 0, y: layout == .sheet ? 300 : (design.position == .bottom ? 60 : (layout == .banner ? -60 : 40)))
        case "pop": card.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        default: break
        }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4, options: [.curveEaseOut]) {
            self.alpha = 1
            self.card.transform = .identity
        }
    }

    func remove() {
        // In a slot the engine says what fills it next.
        guard !inline else { return }
        guard window != nil, look.animation != "none" else {
            removeFromSuperview()
            return
        }
        UIView.animate(withDuration: 0.16, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview() }
    }

    override func accessibilityPerformEscape() -> Bool {
        guard !inline else { return false }
        runner.dismiss()
        return true
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if layout == .banner, hit === self { return nil }
        return hit
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard dimmed, !inline, look.dismissOnTapOutside, layout != .fullscreen, let touch = touches.first, !card.frame.contains(touch.location(in: self)) else { return }
        runner.dismiss()
    }
}

#if canImport(SwiftUI)
public extension View {
    /// Draws FT.Engage in-app messages over this view. `onAction` is offered every action that leaves the message and
    /// `onCustom` draws messages whose layout is `custom`; see `FtEngageInApp.attach`.
    func engageInApp(_ engage: FtEngage, style: InAppStyle = InAppStyle(), onAction: EngageActionHandler? = nil, onCustom: (@MainActor ([String: Any]) -> Void)? = nil, design: EngageDesign? = nil) -> some View {
        onAppear { FtEngageInApp.attach(engage, style: style, onAction: onAction, onCustom: onCustom, design: design) }
    }
}
#endif
#endif
