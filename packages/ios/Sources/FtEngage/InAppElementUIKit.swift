#if canImport(UIKit)
import UIKit

extension InAppBlock {
    var sizeType: String {
        switch self {
        case .heading: return "heading"
        case .text: return "text"
        case .image: return "image"
        case .button: return "button"
        case .divider: return "divider"
        case .spacer: return "spacer"
        case .rating: return "rating"
        case .countdown: return "countdown"
        case .code: return "code"
        }
    }
}

/// Holds one block at the size chosen for it, aligned in the room it has and never wider than it.
@MainActor final class InAppSizedBlock: UIView {
    /// The width that decides between the phone's sizes and the wide ones.
    static var windowWidth: Double {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        return Double(window?.bounds.width ?? UIScreen.main.bounds.width)
    }

    /// The space asked for above a block, or nil for the usual space.
    static func gap(_ box: InAppBlockBox?) -> CGFloat? {
        box?.box(for: windowWidth).gap.map { CGFloat($0) }
    }

    /// `view` as it is when the block has no box of its own.
    static func holding(_ view: UIView, _ block: InAppBlock, _ box: InAppBlockBox?, align: InAppAlign, traits: UITraitCollection? = nil) -> UIView {
        guard let box else { return view }
        let own = box.box(for: windowWidth)
        if own.width == nil && own.widthPct == nil && own.height == nil && own.fit == nil { return view }
        return InAppSizedBlock(view, block, own, align: align, traits: traits)
    }

    private init(_ view: UIView, _ block: InAppBlock, _ own: InAppElementBox, align: InAppAlign, traits: UITraitCollection?) {
        super.init(frame: .zero)
        let scale = UIFontMetrics(forTextStyle: .body).scaledValue(for: 14, compatibleWith: traits) / 14
        let grows = InAppBlockBox.words.contains(block.sizeType)
        let height = own.height.map { CGFloat($0) * (grows ? min(2, max(1, scale)) : 1) }
        let holder = UIView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(holder)
        var rules = [holder.topAnchor.constraint(equalTo: topAnchor), holder.bottomAnchor.constraint(equalTo: bottomAnchor)]
        if let width = own.width {
            let exact = holder.widthAnchor.constraint(equalToConstant: CGFloat(width))
            exact.priority = .required - 1
            rules += [exact, holder.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor)]
        } else if let share = own.widthPct {
            rules.append(holder.widthAnchor.constraint(equalTo: widthAnchor, multiplier: CGFloat(share) / 100))
        } else {
            rules.append(holder.widthAnchor.constraint(equalTo: widthAnchor))
        }
        switch align {
        case .start, .justify: rules.append(holder.leadingAnchor.constraint(equalTo: leadingAnchor))
        case .center: rules.append(holder.centerXAnchor.constraint(equalTo: centerXAnchor))
        case .end: rules.append(holder.trailingAnchor.constraint(equalTo: trailingAnchor))
        }
        NSLayoutConstraint.activate(rules)
        place(view, in: holder, block, own, height: height)
    }

    required init?(coder: NSCoder) { nil }

    private func place(_ view: UIView, in holder: UIView, _ block: InAppBlock, _ own: InAppElementBox, height: CGFloat?) {
        view.translatesAutoresizingMaskIntoConstraints = false
        let narrowest: CGFloat
        switch block {
        case .rating: narrowest = 260
        case .code: narrowest = 160
        default: narrowest = 0
        }
        if let width = own.width, CGFloat(width) < narrowest {
            holder.addSubview(view)
            let shrink = CGFloat(width) / narrowest
            view.transform = CGAffineTransform(scaleX: shrink, y: shrink)
            NSLayoutConstraint.activate([
                view.widthAnchor.constraint(equalToConstant: narrowest),
                view.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
                view.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
                holder.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: shrink),
            ])
            return
        }
        if case .heading = block, let height { return scroll(view, in: holder, height) }
        if case .text = block, let height { return scroll(view, in: holder, height) }
        holder.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: holder.topAnchor), view.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: holder.leadingAnchor), view.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
        ])
        switch block {
        case .button:
            guard let button = Self.button(in: view) else { return }
            if own.width != nil || own.widthPct != nil, button !== view {
                NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: view.leadingAnchor), button.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
            }
            guard let height else { return }
            Self.heights(of: button).forEach { $0.isActive = false }
            button.contentEdgeInsets.top = 2
            button.contentEdgeInsets.bottom = 2
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: height).isActive = true
            let exact = button.heightAnchor.constraint(equalToConstant: height)
            exact.priority = .defaultHigh
            exact.isActive = true
        case .image:
            guard let picture = view as? InAppImageBlock else { return }
            picture.fix(width: own.width, height: height, fit: own.fit)
        case .divider, .spacer:
            guard let height else { return }
            Self.heights(of: view).forEach { $0.constant = height }
        case .rating, .countdown, .code:
            if let height { holder.heightAnchor.constraint(greaterThanOrEqualToConstant: height).isActive = true }
        default: return
        }
    }

    private func scroll(_ view: UIView, in holder: UIView, _ height: CGFloat) {
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(scroll)
        scroll.addSubview(view)
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: holder.topAnchor), scroll.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: holder.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            scroll.heightAnchor.constraint(equalToConstant: height),
            view.topAnchor.constraint(equalTo: content.topAnchor), view.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: content.leadingAnchor), view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            view.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
    }

    private static func button(in view: UIView) -> UIButton? {
        view as? UIButton ?? view.subviews.lazy.compactMap { button(in: $0) }.first
    }

    private static func heights(of view: UIView) -> [NSLayoutConstraint] {
        view.constraints.filter { $0.firstItem === view && $0.firstAttribute == .height && $0.secondItem == nil }
    }
}
#endif
