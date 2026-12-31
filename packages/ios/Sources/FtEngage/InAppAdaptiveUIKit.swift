#if canImport(UIKit)
import UIKit

/// What a message's actions can ask of whatever is showing it.
@MainActor protocol InAppSurface: AnyObject {
    func go(to page: Int)
    func remove()
}

/// The card of a message designed to match the app, drawn from its resolved look: in a slot, or in the overlay.
@MainActor final class InAppAdaptiveCard: UIView {
    let design: InAppDesign
    let runner: InAppRunner
    /// Drawn inside the app's own screen, in a slot: nothing scrolls and there is no entrance.
    let inline: Bool
    private(set) var look: EngageLook
    private var width: CGFloat = 0
    /// Padding and content width the console chose, over the look's own.
    var chosen: InAppFrameSize?
    private var traits = UITraitCollection()
    private(set) var page = 0
    private let pageHost = UIView()
    let dots = UIPageControl()
    var onClose: () -> Void = {}

    init(design: InAppDesign, look: EngageLook, runner: InAppRunner, inline: Bool) {
        self.design = design
        self.look = look
        self.runner = runner
        self.inline = inline
        super.init(frame: .zero)
        let swipes: [UISwipeGestureRecognizer.Direction] = [.left, .right]
        for direction in swipes {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
            swipe.direction = direction
            addGestureRecognizer(swipe)
        }
    }

    required init?(coder: NSCoder) { nil }

    private var banner: Bool { design.layout == .banner }
    private var bare: Bool { design.layout == .image }
    private var side: CGFloat { bare ? 0 : (chosen?.padding.map { CGFloat($0) } ?? CGFloat(look.space) * (banner ? 1.5 : 2.5)) }
    private var gap: CGFloat { CGFloat(look.space) * 1.25 }
    private var full: Bool { !inline && look.frame.presentation == .full }
    var cornerRadius: CGFloat { full ? 0 : (chosen?.radius.map { CGFloat($0) } ?? CGFloat(banner ? min(20, look.cardRadius) : look.cardRadius)) }

    private func color(_ hex: String) -> UIColor { UIColor(engageHex: hex) ?? .label }

    /// Draws again with a new look, width or text size.
    func draw(_ look: EngageLook, width: CGFloat, traits: UITraitCollection) {
        self.look = look
        self.width = width
        self.traits = traits
        subviews.forEach { $0.removeFromSuperview() }
        backgroundColor = bare ? .clear : color(look.colors.surface)
        layer.cornerRadius = cornerRadius

        let body = UIStackView(arrangedSubviews: [pageHost])
        body.axis = .vertical
        if design.layout == .carousel || design.pages.count > 1, design.pages.count > 1 {
            dots.numberOfPages = design.pages.count
            dots.currentPage = page
            dots.currentPageIndicatorTintColor = color(look.colors.accentText)
            dots.pageIndicatorTintColor = color(look.colors.outline)
            dots.isUserInteractionEnabled = false
            dots.accessibilityLabel = "Page"
            body.addArrangedSubview(dots)
        }
        drawPage()

        let closing = design.style.closeButton != false
        let head = UIView()
        head.translatesAutoresizingMaskIntoConstraints = false
        head.heightAnchor.constraint(equalToConstant: bare ? 0 : (closing ? 44 : 8)).isActive = true
        addSubview(head)

        let content: UIView
        if inline {
            content = body
            addSubview(body)
        } else {
            let scroll = UIScrollView()
            scroll.alwaysBounceVertical = false
            content = scroll
            addSubview(scroll)
            body.translatesAutoresizingMaskIntoConstraints = false
            // Full screen centres its content; other cards are as tall as what they hold.
            let holder = full ? UIView() : body
            holder.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(holder)
            var sized = [
                holder.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
                holder.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
                holder.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
                holder.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
                holder.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            ]
            if full {
                holder.addSubview(body)
                sized += [
                    holder.heightAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),
                    body.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
                    body.topAnchor.constraint(greaterThanOrEqualTo: holder.topAnchor),
                    body.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
                    body.widthAnchor.constraint(lessThanOrEqualTo: holder.widthAnchor),
                ]
                let column = body.widthAnchor.constraint(equalToConstant: chosen?.width.map { CGFloat($0) } ?? 10000)
                column.priority = .defaultHigh
                sized.append(column)
                let low = holder.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
                low.priority = .defaultLow
                sized.append(low)
            } else {
                let fit = scroll.frameLayoutGuide.heightAnchor.constraint(equalTo: scroll.contentLayoutGuide.heightAnchor)
                fit.priority = .defaultHigh - 1
                sized.append(fit)
            }
            NSLayoutConstraint.activate(sized)
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        let safe = safeAreaLayoutGuide
        let sheet = !inline && look.frame.presentation == .sheet
        let bottom = full || sheet
            ? content.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -side)
            : content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -side)
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: full ? safe.topAnchor : topAnchor, constant: bare ? 0 : 4),
            head.leadingAnchor.constraint(equalTo: leadingAnchor, constant: side),
            head.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -side),
            content.topAnchor.constraint(equalTo: head.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: full ? safe.leadingAnchor : leadingAnchor, constant: side),
            content.trailingAnchor.constraint(equalTo: full ? safe.trailingAnchor : trailingAnchor, constant: -side),
            bottom,
        ])
        if closing { addClose(head) }
    }

    private func addClose(_ head: UIView) {
        let close = UIButton(type: .system)
        close.accessibilityLabel = "Close"
        let ink = bare ? UIColor.white : color(look.colors.muted)
        close.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold))?.withTintColor(ink, renderingMode: .alwaysOriginal), for: .normal)
        if bare {
            close.backgroundColor = UIColor.black.withAlphaComponent(0.55)
            close.layer.cornerRadius = 22
        }
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addAction(UIAction { [weak self] _ in self?.onClose() }, for: .touchUpInside)
        addSubview(close)
        NSLayoutConstraint.activate([
            close.widthAnchor.constraint(equalToConstant: 44), close.heightAnchor.constraint(equalToConstant: 44),
            close.topAnchor.constraint(equalTo: head.topAnchor, constant: bare ? 4 : 0),
            close.trailingAnchor.constraint(equalTo: head.trailingAnchor, constant: bare ? -4 : min(side, 12)),
        ])
    }

    func go(to target: Int) {
        let next = min(max(0, target), design.pages.count - 1)
        guard next != page else { return }
        page = next
        dots.currentPage = next
        let change = { self.drawPage() }
        if look.motion == "none" || window == nil { change() } else { UIView.transition(with: pageHost, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction], animations: change) }
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout()
    }

    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        guard design.pages.count > 1 else { return }
        go(to: page + (swipe.direction == (look.rtl ? .right : .left) ? 1 : -1))
    }

    private func drawPage() {
        pageHost.subviews.forEach { $0.removeFromSuperview() }
        let blocks = design.pages[page]
        let pageLook = look.pages[page]
        let inner = max(0, width - side * 2)
        let picture = look.frame.imageBeside && !inline ? blocks.firstIndex { block in
            if case .image = block { return true }
            return false
        } : nil
        let rows = pageLook.rows.compactMap { row -> EngageRow? in
            let kept = row.blocks.filter { $0 != picture }
            return kept.isEmpty ? nil : EngageRow(blocks: kept, stacked: row.stacked)
        }
        let columnWidth = picture != nil && !rows.isEmpty ? (inner - gap) / 2 : inner
        let column = UIStackView()
        column.axis = .vertical
        var last: InAppBlock?
        for row in rows {
            let view = rowView(row, blocks, pageLook, columnWidth)
            let asked = InAppSizedBlock.gap(design.blockLayout(page, row.blocks[0]).box)
            if column.arrangedSubviews.isEmpty, let asked {
                let space = UIView()
                space.heightAnchor.constraint(equalToConstant: asked).isActive = true
                column.addArrangedSubview(space)
                column.setCustomSpacing(0, after: space)
            }
            if let previous = column.arrangedSubviews.last {
                var spaced = false
                if case .spacer = last { spaced = true }
                if case .spacer = blocks[row.blocks[0]] { spaced = true }
                if !column.arrangedSubviews.isEmpty, last != nil { column.setCustomSpacing(asked ?? (spaced ? 0 : gap), after: previous) }
            }
            column.addArrangedSubview(view)
            last = blocks[row.blocks[row.blocks.count - 1]]
        }
        var content: UIView = column
        if let picture {
            let image = blockView(picture, blocks, pageLook, inner)
            if rows.isEmpty {
                content = image
            } else {
                let beside = UIStackView(arrangedSubviews: [image, column])
                beside.alignment = .top
                beside.distribution = .fillEqually
                beside.spacing = gap
                content = beside
            }
        }
        pin(content, in: pageHost)
    }

    private func rowView(_ row: EngageRow, _ blocks: [InAppBlock], _ pageLook: EngagePageLook, _ width: CGFloat) -> UIView {
        if row.blocks.count == 1 { return blockView(row.blocks[0], blocks, pageLook, width) }
        let each = (width - gap * CGFloat(row.blocks.count - 1)) / CGFloat(row.blocks.count)
        // Buttons sit side by side only if every label fits on one line.
        let stacked = row.stacked || row.blocks.contains { i in
            guard case .button(let label, _, _) = blocks[i] else { return false }
            let words = font(14, .semibold)
            let used = design.blockLayout(page, i).font?.resolve(over: words, traits: traits) ?? words
            return (label as NSString).size(withAttributes: [.font: used]).width > each - 32
        }
        let stack = UIStackView(arrangedSubviews: row.blocks.map { blockView($0, blocks, pageLook, stacked ? width : each) })
        stack.axis = stacked ? .vertical : .horizontal
        stack.spacing = gap
        if !stacked {
            stack.distribution = .fillEqually
            stack.alignment = .center
        }
        return stack
    }

    /// The app's font at `size` points of a 14 point design, grown with Dynamic Type up to twice its size.
    private func font(_ size: Double, _ weight: UIFont.Weight, heading: Bool = false) -> UIFont {
        let points = CGFloat(size * look.baseSize / 14)
        var base = UIFont.systemFont(ofSize: points, weight: weight)
        if let family = heading ? look.headingFont : look.font {
            let descriptor = UIFontDescriptor(fontAttributes: [.family: family, .traits: [UIFontDescriptor.TraitKey.weight: weight]])
            let found = UIFont(descriptor: descriptor, size: points)
            // An unknown name gives a different family: fall back to the system font.
            if found.familyName == family { base = found } else if let named = UIFont(name: family, size: points) { base = named }
        }
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base, maximumPointSize: points * 2, compatibleWith: traits)
    }

    private func textAlignment(_ align: InAppAlign) -> NSTextAlignment {
        switch align {
        case .start: return look.rtl ? .right : .left
        case .center: return .center
        case .end: return look.rtl ? .left : .right
        case .justify: return .justified
        }
    }

    private func blockView(_ index: Int, _ blocks: [InAppBlock], _ pageLook: EngagePageLook, _ width: CGFloat) -> UIView {
        let box = design.blockLayout(page, index).box
        let placed = pageLook.aligns[index] ?? (banner ? .start : .center)
        return InAppSizedBlock.holding(plainView(index, blocks, pageLook, width), blocks[index], box, align: placed, traits: traits)
    }

    private func plainView(_ index: Int, _ blocks: [InAppBlock], _ pageLook: EngagePageLook, _ width: CGFloat) -> UIView {
        let tall = design.blockLayout(page, index).box?.box(for: InAppSizedBlock.windowWidth).height != nil
        let block = blocks[index]
        let align = pageLook.aligns[index]
        let own = design.blockLayout(page, index).font
        let placed = align ?? (banner ? .start : .center)
        switch block {
        case .heading(let text): return lines(text, font(20, .bold, heading: true), color(look.colors.onSurface), placed, width, header: true, own: own)
        case .text(let text): return lines(text, font(14, .regular), color(look.colors.muted), placed, width, own: own, whole: tall)
        case .button(let title, let style, let actions):
            let button = button(title, style) { [weak runner] in runner?.run(actions, label: title) }
            own?.apply(to: button, traits: traits)
            return align == nil && !banner ? button : hug(button, placed)
        case .divider:
            let line = UIView()
            line.backgroundColor = color(look.colors.outline)
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            return line
        default:
            var legacy = InAppLook(InAppStyle(), design)
            legacy.background = color(look.colors.surface)
            legacy.text = color(look.colors.onSurface)
            legacy.accent = color(look.colors.accentText)
            legacy.buttonText = color(look.colors.onPrimary)
            legacy.radius = CGFloat(look.cardRadius)
            let view = InAppBlocks.view(block, legacy, runner, font: own)
            apply(to: view, placed, keepingFonts: own != nil)
            return view
        }
    }

    /// Gives the shared rating, countdown and code blocks the app's font and the block's alignment.
    private func apply(to view: UIView, _ align: InAppAlign, keepingFonts: Bool) {
        if let label = view as? UILabel {
            label.textAlignment = textAlignment(align)
            if !keepingFonts, look.font != nil, let old = label.font, !old.fontDescriptor.symbolicTraits.contains(.traitMonoSpace) {
                label.font = font(Double(old.pointSize) * 14 / look.baseSize, .regular)
            }
        }
        view.subviews.forEach { apply(to: $0, align, keepingFonts: keepingFonts) }
    }

    private func lines(_ text: String, _ font: UIFont, _ color: UIColor, _ align: InAppAlign, _ width: CGFloat, header: Bool = false, own: InAppFont? = nil, whole: Bool = false) -> UIView {
        let font = own?.resolve(over: font, traits: traits) ?? font
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.textAlignment = textAlignment(align)
        label.numberOfLines = 0
        if header { label.accessibilityTraits = .header }
        if let own, own.lineHeight != nil || own.letterSpacing != nil {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = label.textAlignment
            if let height = own.lineHeight { paragraph.lineHeightMultiple = CGFloat(height) * font.pointSize / font.lineHeight }
            label.attributedText = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .kern: CGFloat(own.letterSpacing ?? 0), .paragraphStyle: paragraph])
        }
        guard let most = look.frame.maxLines, !inline, !whole,
              (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height > font.lineHeight * CGFloat(most) + 1
        else { return label }
        label.numberOfLines = most
        let more = UIButton(type: .system)
        more.setTitle("More", for: .normal)
        more.setTitleColor(self.color(look.colors.accentText), for: .normal)
        more.titleLabel?.font = self.font(14, .semibold)
        more.contentHorizontalAlignment = .leading
        more.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        more.addAction(UIAction { [weak self, weak label, weak more] _ in
            label?.numberOfLines = 0
            more?.isHidden = true
            self?.superview?.setNeedsLayout()
        }, for: .touchUpInside)
        let box = UIStackView(arrangedSubviews: [label, more])
        box.axis = .vertical
        return box
    }

    private func button(_ title: String, _ style: InAppButtonStyle, _ tap: @escaping @MainActor () -> Void) -> UIButton {
        let b = EngageButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = font(14, .semibold)
        b.titleLabel?.numberOfLines = 0
        b.titleLabel?.textAlignment = .center
        let height = CGFloat(look.buttonHeight)
        b.layer.cornerRadius = min(CGFloat(look.buttonRadius), height / 2)
        switch style {
        case .primary:
            b.setTitleColor(color(look.colors.onPrimary), for: .normal)
            b.backgroundColor = color(look.colors.primary)
            if look.primaryOutline {
                b.layer.borderWidth = 1
                b.layer.borderColor = color(look.colors.onSurface).cgColor
            }
        case .secondary:
            b.setTitleColor(color(look.colors.accentText), for: .normal)
            b.layer.borderWidth = 1.5
            b.layer.borderColor = color(look.colors.accentText).cgColor
        case .text:
            b.setTitleColor(color(look.colors.accentText), for: .normal)
        }
        b.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: height).isActive = true
        b.addAction(UIAction { _ in tap() }, for: .touchUpInside)
        return b
    }

    private func hug(_ view: UIView, _ align: InAppAlign) -> UIView {
        let box = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(view)
        var constraints = [
            view.topAnchor.constraint(equalTo: box.topAnchor), view.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            view.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor), view.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor),
        ]
        switch align {
        case .start, .justify: constraints.append(view.leadingAnchor.constraint(equalTo: box.leadingAnchor))
        case .center: constraints.append(view.centerXAnchor.constraint(equalTo: box.centerXAnchor))
        case .end: constraints.append(view.trailingAnchor.constraint(equalTo: box.trailingAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        return box
    }

    private func pin(_ view: UIView, in box: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: box.topAnchor), view.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: box.leadingAnchor), view.trailingAnchor.constraint(equalTo: box.trailingAnchor),
        ])
    }
}

/// A button whose height follows a label that wraps.
final class EngageButton: UIButton {
    override var intrinsicContentSize: CGSize {
        var size = super.intrinsicContentSize
        if let label = titleLabel, bounds.width > 0 {
            let room = bounds.width - contentEdgeInsets.left - contentEdgeInsets.right
            let text = label.sizeThatFits(CGSize(width: room, height: .greatestFiniteMagnitude))
            size.height = max(size.height, text.height + contentEdgeInsets.top + contentEdgeInsets.bottom)
        }
        return size
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel?.preferredMaxLayoutWidth = bounds.width - contentEdgeInsets.left - contentEdgeInsets.right
        if intrinsicContentSize.height > bounds.height + 0.5 { invalidateIntrinsicContentSize() }
    }
}

/// An adaptive message on screen. Its look is worked out again when the theme, the text size or the window changes.
@MainActor final class InAppAdaptiveOverlay: UIView, InAppSurface {
    let design: InAppDesign
    let card: InAppAdaptiveCard
    private let runner: InAppRunner
    private let style: InAppStyle
    private let mapped: EngageDesign?
    private var placed: [NSLayoutConstraint] = []
    private var drawnFor: (look: EngageLook, size: CGSize, scale: Double)?

    var look: EngageLook { card.look }

    static func environment(_ window: UIView, _ mapped: EngageDesign?, _ style: InAppStyle) -> EngageLookEnv {
        // A message over the app is a raised layer: in dark mode the system background is lifted off black.
        let traits = UITraitCollection(traitsFrom: [window.traitCollection, UITraitCollection(userInterfaceLevel: .elevated)])
        return EngageTheme.environment(window.bounds.size, traits, tint: window.tintColor, design: mapped, style: style)
    }

    /// Nil for a design saved without `adapt: 1`: it is drawn as before.
    init?(design: InAppDesign, window: UIWindow, mapped: EngageDesign?, style: InAppStyle, runner: InAppRunner) {
        guard design.adapt == 1, let look = resolveLook(design, Self.environment(window, mapped, style)) else { return nil }
        self.design = design
        self.runner = runner
        self.style = style
        self.mapped = mapped
        card = InAppAdaptiveCard(design: design, look: look, runner: runner, inline: false)
        super.init(frame: window.bounds)
        runner.overlay = self
        card.onClose = { [weak runner] in runner?.dismiss() }
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        draw(look, window)
        UIAccessibility.post(notification: .screenChanged, argument: card)
    }

    required init?(coder: NSCoder) { nil }

    private func draw(_ look: EngageLook, _ window: UIView) {
        let presentation = look.frame.presentation
        let dimmed = presentation == .dialog || presentation == .sheet
        backgroundColor = dimmed ? UIColor.black.withAlphaComponent(CGFloat(design.style.overlay ?? 0.45)) : .clear
        accessibilityViewIsModal = dimmed
        card.chosen = design.size?.on(window, layout: design.layout.rawValue)
        let width = min(CGFloat(card.chosen?.width ?? Int(look.frame.width)), window.bounds.width)
        card.draw(look, width: width, traits: window.traitCollection)
        card.layer.maskedCorners = presentation == .sheet ? [.layerMinXMinYCorner, .layerMaxXMinYCorner] : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = presentation == .full || design.layout == .image ? 0 : 0.25
        card.layer.shadowRadius = 24
        card.clipsToBounds = design.layout == .image
        place(look, width)
        InAppImageBlock.show(in: card, fit: card.chosen?.fit, aspect: card.chosen?.aspect)
        drawnFor = (look, window.bounds.size, EngageTheme.textScale(window.traitCollection))
    }

    private func place(_ look: EngageLook, _ width: CGFloat) {
        NSLayoutConstraint.deactivate(placed)
        let guide = safeAreaLayoutGuide
        let frame = look.frame
        if frame.presentation == .full {
            placed = [card.topAnchor.constraint(equalTo: topAnchor), card.bottomAnchor.constraint(equalTo: bottomAnchor), card.leadingAnchor.constraint(equalTo: leadingAnchor), card.trailingAnchor.constraint(equalTo: trailingAnchor)]
            NSLayoutConstraint.activate(placed)
            return
        }
        let sheet = frame.presentation == .sheet
        if let f = card.chosen {
            let own: InAppPosition = frame.place == .top || frame.place == .topEnd ? .top : (frame.place == .center ? .center : .bottom)
            placed = sizedConstraints(f, card: card, host: self, position: own, sheet: sheet)
            NSLayoutConstraint.activate(placed)
            return
        }
        let wide = card.widthAnchor.constraint(equalToConstant: CGFloat(frame.width))
        wide.priority = .defaultHigh + 1
        let tall = frame.short || sheet
            ? card.heightAnchor.constraint(lessThanOrEqualTo: guide.heightAnchor, constant: sheet ? 0 : -16)
            : card.heightAnchor.constraint(lessThanOrEqualTo: guide.heightAnchor, multiplier: 0.9)
        var all = [wide, tall, card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor)]
        switch frame.place {
        case .topEnd, .bottomEnd: all.append(card.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16))
        default: all.append(card.centerXAnchor.constraint(equalTo: centerXAnchor))
        }
        if sheet {
            all.append(card.bottomAnchor.constraint(equalTo: bottomAnchor))
        } else {
            switch frame.place {
            case .top, .topEnd: all.append(card.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16))
            case .bottom, .bottomEnd: all.append(card.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16))
            case .center:
                let middle = card.centerYAnchor.constraint(equalTo: guide.centerYAnchor)
                middle.priority = .defaultHigh
                all.append(middle)
            }
        }
        if #available(iOS 15, *) { all.append(card.bottomAnchor.constraint(lessThanOrEqualTo: keyboardLayoutGuide.topAnchor, constant: sheet ? 0 : -8)) }
        placed = all
        NSLayoutConstraint.activate(placed)
    }

    private func refresh() {
        guard let window = superview, let drawnFor, let next = resolveLook(design, Self.environment(window, mapped, style)) else { return }
        let scale = EngageTheme.textScale(window.traitCollection)
        if next != drawnFor.look || window.bounds.size != drawnFor.size || scale != drawnFor.scale { draw(next, window) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let size = drawnFor?.size, let window = superview, window.bounds.size != size { DispatchQueue.main.async { [weak self] in self?.refresh() } }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    func go(to page: Int) { card.go(to: page) }

    func animateIn() {
        guard look.motion != "none" else { return }
        alpha = 0
        switch look.motion {
        case "slide": card.transform = CGAffineTransform(translationX: 0, y: look.frame.place == .top || look.frame.place == .topEnd ? -60 : (look.frame.presentation == .sheet ? 300 : 40))
        case "pop": card.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        default: break
        }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4, options: [.curveEaseOut]) {
            self.alpha = 1
            self.card.transform = .identity
        }
    }

    func remove() {
        guard window != nil, look.motion != "none" else {
            removeFromSuperview()
            return
        }
        UIView.animate(withDuration: 0.16, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview() }
    }

    override func accessibilityPerformEscape() -> Bool {
        runner.dismiss()
        return true
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if look.frame.presentation == .banner, hit === self { return nil }
        return hit
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let presentation = look.frame.presentation
        guard presentation == .dialog || presentation == .sheet, design.style.dismissOnTapOutside != false,
              let touch = touches.first, !card.frame.contains(touch.location(in: self)) else { return }
        runner.dismiss()
    }
}
#endif
