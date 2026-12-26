import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// How one block of words is set. Anything left out keeps your app's own look.
public struct InAppFont: Sendable, Equatable {
    /// `system`, `serif`, `mono`, or the family name of a font your app already ships.
    public var family: String?
    /// 100 to 900 in steps of 100.
    public var weight: Int?
    /// Points at the normal text size; Dynamic Type still applies.
    public var size: Int?
    /// A multiple of the size.
    public var lineHeight: Double?
    public var letterSpacing: Double?
    public var italic: Bool

    public init(family: String? = nil, weight: Int? = nil, size: Int? = nil, lineHeight: Double? = nil, letterSpacing: Double? = nil, italic: Bool = false) {
        self.family = family
        self.weight = weight
        self.size = size
        self.lineHeight = lineHeight
        self.letterSpacing = letterSpacing
        self.italic = italic
    }

    /// Reads a `font` object, keeping only the parts that are valid.
    static func parse(_ raw: Any?) -> InAppFont? {
        guard let j = raw as? [String: Any] else { return nil }
        func number(_ key: String, _ range: ClosedRange<Double>) -> Double? {
            guard let n = j[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), range.contains(n.doubleValue) else { return nil }
            return n.doubleValue
        }
        let family = (j["family"] as? String).flatMap { $0.range(of: "^[A-Za-z0-9 _-]{1,48}$", options: .regularExpression) != nil ? $0 : nil }
        let font = InAppFont(
            family: family,
            weight: number("weight", 100...900).map { Int($0) / 100 * 100 },
            size: number("size", 10...48).map { Int($0.rounded()) },
            lineHeight: number("lineHeight", 0.9...2.2),
            letterSpacing: number("letterSpacing", -1...6),
            italic: j["italic"] as? Bool == true
        )
        return font == InAppFont() ? nil : font
    }
}

#if canImport(UIKit)
extension InAppFont {
    private static let weights: [UIFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]

    /// `base` set the way the block asked. A size is grown with Dynamic Type, up to twice; without one, `base` keeps
    /// the size it already has. A family the app does not have keeps the base one.
    func resolve(over base: UIFont, traits: UITraitCollection? = nil) -> UIFont {
        let points = size.map { CGFloat($0) } ?? base.pointSize
        let baseTraits = base.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        let held = (baseTraits?[.weight] as? NSNumber).map { UIFont.Weight(CGFloat($0.doubleValue)) } ?? .regular
        let wanted = weight.map { Self.weights[$0 / 100 - 1] } ?? held

        func named(_ name: String) -> UIFont? {
            let descriptor = UIFontDescriptor(fontAttributes: [.family: name, .traits: [UIFontDescriptor.TraitKey.weight: wanted]])
            let found = UIFont(descriptor: descriptor, size: points)
            return found.familyName == name ? found : UIFont(name: name, size: points)
        }
        func system(_ design: UIFontDescriptor.SystemDesign?) -> UIFont {
            let plain = UIFont.systemFont(ofSize: points, weight: wanted)
            guard let design, let descriptor = plain.fontDescriptor.withDesign(design) else { return plain }
            return UIFont(descriptor: descriptor, size: points)
        }

        let own = base.fontName.hasPrefix(".") ? system(nil) : (named(base.familyName) ?? base.withSize(points))
        var result: UIFont
        switch family {
        case nil: result = own
        case "system": result = system(nil)
        case "serif": result = system(.serif)
        case "mono": result = system(.monospaced)
        case let name?: result = named(name) ?? own
        }
        if italic, let descriptor = result.fontDescriptor.withSymbolicTraits(result.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            result = UIFont(descriptor: descriptor, size: points)
        }
        guard size != nil else { return result }
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: result, maximumPointSize: points * 2, compatibleWith: traits)
    }

    private func attributes(_ font: UIFont, _ color: UIColor, _ alignment: NSTextAlignment) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        if let lineHeight { paragraph.lineHeightMultiple = CGFloat(lineHeight) * font.pointSize / font.lineHeight }
        return [.font: font, .foregroundColor: color, .kern: CGFloat(letterSpacing ?? 0), .paragraphStyle: paragraph]
    }

    private var spaced: Bool { lineHeight != nil || letterSpacing != nil }

    @MainActor func apply(to label: UILabel, traits: UITraitCollection? = nil) {
        label.font = resolve(over: label.font, traits: traits)
        if spaced, let text = label.text {
            label.attributedText = NSAttributedString(string: text, attributes: attributes(label.font, label.textColor, label.textAlignment))
        }
    }

    @MainActor func apply(to button: UIButton, traits: UITraitCollection? = nil) {
        guard let label = button.titleLabel else { return }
        label.font = resolve(over: label.font, traits: traits)
        if spaced, let title = button.title(for: .normal), let color = button.titleColor(for: .normal) {
            button.setAttributedTitle(NSAttributedString(string: title, attributes: attributes(label.font, color, .center)), for: .normal)
        }
    }
}
#endif
