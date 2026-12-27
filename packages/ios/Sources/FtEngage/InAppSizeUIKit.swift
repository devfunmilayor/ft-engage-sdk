#if canImport(UIKit)
import UIKit

extension InAppSize {
    /// The size for this window, or nil when there is none for it.
    @MainActor func on(_ view: UIView, layout: String) -> InAppFrameSize? {
        let inset = view.safeAreaInsets
        let font = UIFontMetrics.default.scaledValue(for: 14, compatibleWith: view.traitCollection) / 14
        return resolve(
            layout: layout, width: Double(view.bounds.width), height: Double(view.bounds.height),
            safeTop: Double(inset.top), safeBottom: Double(inset.bottom), safeLeft: Double(inset.left), safeRight: Double(inset.right),
            textScale: Double(font)
        )
    }
}

/// The constraints that hold `card` to a chosen size inside `host`, never past its safe area.
@MainActor func sizedConstraints(_ f: InAppFrameSize, card: UIView, host: UIView, position: InAppPosition, sheet: Bool) -> [NSLayoutConstraint] {
    let guide = host.safeAreaLayoutGuide
    var all = [card.centerXAnchor.constraint(equalTo: guide.centerXAnchor), card.widthAnchor.constraint(lessThanOrEqualTo: host.widthAnchor)]
    let width = card.widthAnchor.constraint(equalToConstant: CGFloat(f.width ?? min(420, f.maxWidth - f.margin * 2)))
    width.priority = .defaultHigh + 1
    all.append(width)
    all.append(card.heightAnchor.constraint(lessThanOrEqualTo: guide.heightAnchor, constant: sheet ? 0 : -2 * CGFloat(f.margin)))
    if let h = f.height {
        let height = card.heightAnchor.constraint(equalToConstant: CGFloat(h) + (sheet ? host.safeAreaInsets.bottom : 0))
        height.priority = .defaultHigh + 1
        all.append(height)
    }
    let margin = CGFloat(f.margin)
    let place = f.position.flatMap(InAppPosition.init(rawValue:)) ?? position
    if sheet {
        all.append(card.bottomAnchor.constraint(equalTo: host.bottomAnchor))
    } else {
        switch place {
        case .top: all.append(card.topAnchor.constraint(equalTo: guide.topAnchor, constant: margin))
        case .center: all.append(card.centerYAnchor.constraint(equalTo: guide.centerYAnchor))
        case .bottom: all.append(card.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -margin))
        }
    }
    return all
}
#endif
