#if canImport(UIKit)
import UIKit

/// Pictures for in-app messages: kept in memory and on disk, so a message looks the same offline and loads fast.
@MainActor enum InAppImages {
    private static let memory = NSCache<NSURL, UIImage>()
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 20 << 20, diskCapacity: 100 << 20, diskPath: "ftengage_inapp")
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    /// Puts a picture in the cache, so previews and tests need no network.
    static func prime(_ url: URL, _ image: UIImage) { memory.setObject(image, forKey: url as NSURL) }

    static func load(_ url: URL, _ done: @escaping @MainActor (UIImage?) -> Void) {
        if let hit = memory.object(forKey: url as NSURL) {
            done(hit)
            return
        }
        session.dataTask(with: url) { data, response, _ in
            let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            let picture = ok ? data.flatMap { UIImage(data: $0) } : nil
            DispatchQueue.main.async {
                if let picture { memory.setObject(picture, forKey: url as NSURL) }
                done(picture)
            }
        }.resume()
    }
}

/// The colours and shape one message draws with: your `InAppStyle`, then whatever the message sets for itself.
struct InAppLook {
    var background: UIColor, text: UIColor, accent: UIColor, buttonText: UIColor
    var radius: CGFloat, overlay: CGFloat
    var dismissOnTapOutside: Bool, closeButton: Bool
    var animation: String

    init(_ base: InAppStyle, _ design: InAppDesign) {
        let s = design.style
        background = s.background.flatMap(UIColor.init(engageHex:)) ?? base.background
        text = s.text.flatMap(UIColor.init(engageHex:)) ?? base.text
        accent = s.accent.flatMap(UIColor.init(engageHex:)) ?? base.accent
        buttonText = s.buttonText.flatMap(UIColor.init(engageHex:)) ?? base.buttonText
        radius = CGFloat(s.radius ?? Int(base.radius))
        let banner = design.layout == .banner
        overlay = CGFloat(s.overlay ?? 0.45)
        dismissOnTapOutside = s.dismissOnTapOutside ?? (design.layout != .fullscreen)
        closeButton = s.closeButton ?? true
        animation = s.animation ?? (banner || design.layout == .sheet ? "slide" : design.layout == .fullscreen ? "fade" : "pop")
        if UIAccessibility.isReduceMotionEnabled { animation = "none" }
    }
}

extension UIColor {
    convenience init?(engageHex s: String) {
        guard s.hasPrefix("#"), s.count == 7, let v = UInt32(s.dropFirst(), radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

/// Builds the view for each kind of block.
@MainActor enum InAppBlocks {
    static func view(_ block: InAppBlock, _ look: InAppLook, _ runner: InAppRunner, font: InAppFont? = nil) -> UIView {
        switch block {
        case .heading(let text):
            let view = label(text, .title3, look.text, bold: true, header: true)
            font?.apply(to: view)
            return view
        case .text(let text):
            let view = label(text, .body, look.text.withAlphaComponent(0.85))
            font?.apply(to: view)
            return view
        case .image(let url, let alt, let aspect, let spots): return InAppImageBlock(url: url, alt: alt, aspect: aspect, spots: spots, look: look, runner: runner)
        case .button(let title, let style, let actions):
            let view = button(title, style, look, runner) { runner.run(actions, label: title) }
            font?.apply(to: view)
            return view
        case .divider:
            let line = UIView()
            line.backgroundColor = look.text.withAlphaComponent(0.15)
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            line.isAccessibilityElement = false
            return line
        case .spacer(let size):
            let space = UIView()
            space.heightAnchor.constraint(equalToConstant: CGFloat(size)).isActive = true
            space.isAccessibilityElement = false
            return space
        case .rating(let emoji, let event, let title): return InAppRatingBlock(emoji: emoji, event: event, title: title, look: look, runner: runner, font: font)
        case .countdown(let until, let title): return InAppCountdownBlock(until: until, title: title, look: look, font: font)
        case .code(let code, let title): return codeBlock(code, title, look, runner, font)
        }
    }

    static func label(_ text: String, _ style: UIFont.TextStyle, _ color: UIColor, bold: Bool = false, header: Bool = false) -> UILabel {
        let l = UILabel()
        l.text = text
        let base = UIFont.preferredFont(forTextStyle: style)
        l.font = bold ? UIFont(descriptor: base.fontDescriptor.withSymbolicTraits(.traitBold) ?? base.fontDescriptor, size: 0) : base
        l.adjustsFontForContentSizeCategory = true
        l.textColor = color
        l.numberOfLines = 0
        if header { l.accessibilityTraits = .header }
        return l
    }

    static func button(_ title: String, _ style: InAppButtonStyle, _ look: InAppLook, _ runner: InAppRunner, _ tap: @escaping @MainActor () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        b.titleLabel?.adjustsFontForContentSizeCategory = true
        b.titleLabel?.numberOfLines = 0
        b.titleLabel?.textAlignment = .center
        b.layer.cornerRadius = min(12, max(6, look.radius - 6))
        switch style {
        case .primary:
            b.setTitleColor(look.buttonText, for: .normal)
            b.backgroundColor = look.accent
        case .secondary:
            b.setTitleColor(look.accent, for: .normal)
            b.layer.borderWidth = 1.5
            b.layer.borderColor = look.accent.cgColor
        case .text:
            b.setTitleColor(look.accent, for: .normal)
        }
        b.contentEdgeInsets = UIEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        b.addAction(UIAction { _ in tap() }, for: .touchUpInside)
        return b
    }

    private static func codeBlock(_ code: String, _ title: String?, _ look: InAppLook, _ runner: InAppRunner, _ font: InAppFont?) -> UIView {
        let box = UIStackView()
        box.axis = .vertical
        box.spacing = 4
        if let title { box.addArrangedSubview(label(title, .footnote, look.text.withAlphaComponent(0.7))) }
        let pill = UIButton(type: .system)
        pill.setTitle(code, for: .normal)
        pill.titleLabel?.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .monospacedSystemFont(ofSize: 20, weight: .semibold))
        if let font, let old = pill.titleLabel?.font { pill.titleLabel?.font = font.resolve(over: old) }
        pill.titleLabel?.adjustsFontForContentSizeCategory = true
        pill.setTitleColor(look.text, for: .normal)
        pill.backgroundColor = look.text.withAlphaComponent(0.08)
        pill.layer.cornerRadius = 10
        pill.layer.borderWidth = 1
        pill.layer.borderColor = look.text.withAlphaComponent(0.2).cgColor
        pill.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        pill.accessibilityLabel = "\(title ?? "Code") \(code)"
        pill.accessibilityHint = "Copies the code"
        pill.addAction(UIAction { [weak pill] _ in
            runner.run([.copy(code)])
            pill?.setTitle("Copied", for: .normal)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { pill?.setTitle(code, for: .normal) }
        }, for: .touchUpInside)
        box.addArrangedSubview(pill)
        return box
    }
}

/// A picture with optional tappable areas on it.
final class InAppImageBlock: UIView {
    private let picture = UIImageView()
    private let spots: [(InAppHotspot, UIButton)]
    private var ratio: NSLayoutConstraint?
    private var chosenRatio = false

    @MainActor static func show(in view: UIView, fit: String?, aspect: Double?) {
        guard fit != nil || aspect != nil else { return }
        if let block = view as? InAppImageBlock {
            if let fit { block.picture.contentMode = fit == "contain" ? .scaleAspectFit : .scaleAspectFill }
            if let aspect {
                block.setRatio(CGFloat(1 / aspect))
                block.chosenRatio = true
            }
        }
        view.subviews.forEach { show(in: $0, fit: fit, aspect: aspect) }
    }

    @MainActor init(url: URL, alt: String?, aspect: InAppImageAspect, spots: [InAppHotspot], look: InAppLook, runner: InAppRunner) {
        self.spots = spots.map { spot in
            let b = UIButton(type: .custom)
            b.accessibilityLabel = spot.label ?? "Open"
            b.addAction(UIAction { _ in runner.run(spot.actions, label: spot.label) }, for: .touchUpInside)
            return (spot, b)
        }
        super.init(frame: .zero)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = max(0, look.radius - 6)
        picture.translatesAutoresizingMaskIntoConstraints = false
        picture.isAccessibilityElement = alt != nil
        picture.accessibilityLabel = alt
        picture.accessibilityTraits = .image
        addSubview(picture)
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: topAnchor), picture.bottomAnchor.constraint(equalTo: bottomAnchor),
            picture.leadingAnchor.constraint(equalTo: leadingAnchor), picture.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        let height: CGFloat? = [.wide: 9 / 16, .square: 1, .tall: 4 / 3][aspect]
        setRatio(height ?? 0)
        for (_, b) in self.spots { addSubview(b) }
        isHidden = false
        InAppImages.load(url) { [weak self] image in
            guard let self else { return }
            guard let image else {
                self.isHidden = true
                return
            }
            self.picture.image = image
            if aspect == .fit && !self.chosenRatio { self.setRatio(image.size.height / max(1, image.size.width)) }
        }
    }

    required init?(coder: NSCoder) { nil }

    /// The size and fit chosen for this picture alone. A width and height in points keep that shape when narrowed.
    @MainActor func fix(width: Int?, height: CGFloat?, fit: String?) {
        if let fit { picture.contentMode = fit == "contain" ? .scaleAspectFit : .scaleAspectFill }
        guard let height else { return }
        chosenRatio = true
        if let width {
            setRatio(height / CGFloat(width))
        } else {
            ratio?.isActive = false
            ratio = heightAnchor.constraint(equalToConstant: height)
            ratio?.priority = .required - 1
            ratio?.isActive = true
        }
    }

    private func setRatio(_ r: CGFloat) {
        ratio?.isActive = false
        ratio = heightAnchor.constraint(equalTo: widthAnchor, multiplier: r)
        ratio?.priority = .required - 1
        ratio?.isActive = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (spot, b) in spots {
            b.frame = CGRect(x: spot.x * bounds.width, y: spot.y * bounds.height, width: spot.w * bounds.width, height: spot.h * bounds.height)
        }
    }
}

/// Five stars or faces; the tap is sent as the block's event with the number chosen.
final class InAppRatingBlock: UIStackView {
    private let buttons: [UIButton]
    private let emoji: Bool

    @MainActor init(emoji: Bool, event: String?, title: String?, look: InAppLook, runner: InAppRunner, font: InAppFont? = nil) {
        self.emoji = emoji
        let faces = ["😠", "😕", "😐", "🙂", "😍"]
        buttons = (1...5).map { n in
            let b = UIButton(type: .system)
            b.setTitle(emoji ? faces[n - 1] : "☆", for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: emoji ? 32 : 34)
            b.setTitleColor(look.accent, for: .normal)
            b.accessibilityLabel = "\(n) out of 5"
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            return b
        }
        super.init(frame: .zero)
        axis = .vertical
        spacing = 6
        if let title {
            let label = InAppBlocks.label(title, .subheadline, look.text.withAlphaComponent(0.85))
            font?.apply(to: label)
            addArrangedSubview(label)
        }
        let row = UIStackView(arrangedSubviews: buttons)
        row.distribution = .fillEqually
        addArrangedSubview(row)
        for (i, b) in buttons.enumerated() {
            b.addAction(UIAction { [weak self] _ in
                self?.pick(i + 1)
                runner.interacted(event ?? "inapp.rated", ["value": String(i + 1)])
            }, for: .touchUpInside)
        }
    }

    required init(coder: NSCoder) { fatalError() }

    private func pick(_ n: Int) {
        for (i, b) in buttons.enumerated() {
            if emoji {
                b.alpha = i + 1 == n ? 1 : 0.35
                b.transform = i + 1 == n && !UIAccessibility.isReduceMotionEnabled ? CGAffineTransform(scaleX: 1.2, y: 1.2) : .identity
            } else {
                b.setTitle(i < n ? "★" : "☆", for: .normal)
            }
            b.accessibilityTraits = i + 1 == n ? [.button, .selected] : .button
        }
    }
}

/// Counts down to a moment, once a second, and stops when it leaves the screen.
final class InAppCountdownBlock: UIStackView {
    private let until: Date
    private let time = UILabel()
    private var timer: Timer?

    @MainActor init(until: Date, title: String?, look: InAppLook, font: InAppFont? = nil) {
        self.until = until
        super.init(frame: .zero)
        axis = .vertical
        spacing = 2
        if let title { addArrangedSubview(InAppBlocks.label(title, .footnote, look.text.withAlphaComponent(0.7))) }
        time.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .monospacedDigitSystemFont(ofSize: 24, weight: .bold))
        if let font { time.font = font.resolve(over: time.font) }
        time.adjustsFontForContentSizeCategory = true
        time.textColor = look.accent
        time.accessibilityTraits = .updatesFrequently
        addArrangedSubview(time)
        tick()
    }

    required init(coder: NSCoder) { fatalError() }

    @MainActor private func tick() {
        let left = Int(until.timeIntervalSinceNow)
        if left <= 0 {
            time.text = "Ended"
            timer?.invalidate()
            return
        }
        let d = left / 86_400, h = left % 86_400 / 3_600, m = left % 3_600 / 60, s = left % 60
        time.text = d > 0 ? String(format: "%dd %02dh %02dm", d, h, m) : String(format: "%02d:%02d:%02d", h, m, s)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        timer?.invalidate()
        guard newWindow != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
    }
}
#endif
