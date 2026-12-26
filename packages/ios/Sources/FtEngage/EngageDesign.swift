#if canImport(UIKit)
import UIKit

/// Your app's colours for one mode, for `EngageDesign.light` and `EngageDesign.dark`.
public struct EngageDesignColors: Sendable {
    public var primary: UIColor?
    public var onPrimary: UIColor?
    public var surface: UIColor?
    public var onSurface: UIColor?
    public var muted: UIColor?
    public var outline: UIColor?
    public init(primary: UIColor? = nil, onPrimary: UIColor? = nil, surface: UIColor? = nil, onSurface: UIColor? = nil, muted: UIColor? = nil, outline: UIColor? = nil) {
        self.primary = primary
        self.onPrimary = onPrimary
        self.surface = surface
        self.onSurface = onSurface
        self.muted = muted
        self.outline = outline
    }
}

/// Tells messages designed to match your app what the SDK cannot read for itself. Without it they take the window's
/// `tintColor`, the system background and label colours and light or dark. The colours given at the top apply in
/// both modes and `light` or `dark` replace them for one. A colour set on the campaign still wins. Messages saved
/// without "match the app" are not affected.
///
///     FtEngageInApp.attach(engage, design: EngageDesign(radius: 12, font: "Inter"))
public struct EngageDesign: Sendable {
    public var primary: UIColor?
    public var onPrimary: UIColor?
    public var surface: UIColor?
    public var onSurface: UIColor?
    public var muted: UIColor?
    public var outline: UIColor?
    public var light: EngageDesignColors?
    public var dark: EngageDesignColors?
    /// Corner radius of the message.
    public var radius: CGFloat?
    public var buttonRadius: CGFloat?
    public var buttonHeight: CGFloat?
    /// The name of a font family your app ships.
    public var font: String?
    public var headingFont: String?
    /// The size of your body text, before Dynamic Type.
    public var baseSize: CGFloat?
    /// The spacing unit, 8 by default.
    public var space: CGFloat?
    public init(
        primary: UIColor? = nil, onPrimary: UIColor? = nil, surface: UIColor? = nil, onSurface: UIColor? = nil,
        muted: UIColor? = nil, outline: UIColor? = nil, light: EngageDesignColors? = nil, dark: EngageDesignColors? = nil,
        radius: CGFloat? = nil, buttonRadius: CGFloat? = nil, buttonHeight: CGFloat? = nil, font: String? = nil,
        headingFont: String? = nil, baseSize: CGFloat? = nil, space: CGFloat? = nil
    ) {
        self.primary = primary
        self.onPrimary = onPrimary
        self.surface = surface
        self.onSurface = onSurface
        self.muted = muted
        self.outline = outline
        self.light = light
        self.dark = dark
        self.radius = radius
        self.buttonRadius = buttonRadius
        self.buttonHeight = buttonHeight
        self.font = font
        self.headingFont = headingFont
        self.baseSize = baseSize
        self.space = space
    }
}

/// Reads what can be known about the app's look. Only values chosen for the whole app: nothing on screen.
@MainActor enum EngageTheme {
    /// The body text size of iOS before Dynamic Type.
    static let bodySize: Double = 17

    private static func channels(_ color: UIColor, _ traits: UITraitCollection) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a), a > 0 else { return nil }
        return (r, g, b, a)
    }

    /// `#RRGGBB` as the screen shows it, blended over `under` when see-through.
    static func hex(_ color: UIColor?, _ traits: UITraitCollection, under: String? = nil) -> String? {
        guard let color, let c = channels(color, traits) else { return nil }
        func byte(_ v: CGFloat) -> Int { min(255, max(0, Int((v * 255).rounded()))) }
        let solid = EngageColorMath.hex([byte(c.r), byte(c.g), byte(c.b)])
        if c.a >= 0.999 { return solid }
        return under.map { EngageColorMath.mix($0, solid, Int((c.a * 100).rounded()), 100) }
    }

    static func dark(_ traits: UITraitCollection) -> Bool { traits.userInterfaceStyle == .dark }

    private static func traits(_ base: UITraitCollection, dark: Bool) -> UITraitCollection {
        UITraitCollection(traitsFrom: [base, UITraitCollection(userInterfaceStyle: dark ? .dark : .light)])
    }

    /// `tint` can be missing where there is no application, such as in a test host.
    static func auto(_ traits: UITraitCollection, tint: UIColor?) -> EngageScheme {
        let surface = hex(.systemBackground, traits)
        return EngageScheme(
            surface: surface,
            onSurface: hex(.label, traits, under: surface),
            onSurfaceMuted: hex(.secondaryLabel, traits, under: surface),
            outline: hex(.separator, traits, under: surface),
            primary: hex(tint, traits, under: surface)
        )
    }

    /// What the developer declared for one mode: `design` first, then what was changed in `style`.
    static func mapped(_ design: EngageDesign?, _ style: InAppStyle, _ traits: UITraitCollection, dark: Bool) -> EngageScheme {
        let mine = self.traits(traits, dark: dark)
        let mode = dark ? design?.dark : design?.light
        let plain = InAppStyle()
        func changed(_ a: UIColor, _ b: UIColor) -> UIColor? { a.isEqual(b) ? nil : a }
        let surface = hex(mode?.surface ?? design?.surface ?? changed(style.background, plain.background), mine)
        let under = surface ?? (dark ? "#000000" : "#FFFFFF")
        let primary = hex(mode?.primary ?? design?.primary ?? changed(style.accent, plain.accent), mine, under: under)
        return EngageScheme(
            surface: surface,
            onSurface: hex(mode?.onSurface ?? design?.onSurface ?? changed(style.text, plain.text), mine, under: under),
            onSurfaceMuted: hex(mode?.muted ?? design?.muted, mine, under: under),
            outline: hex(mode?.outline ?? design?.outline, mine, under: under),
            primary: primary,
            onPrimary: hex(mode?.onPrimary ?? design?.onPrimary ?? changed(style.buttonText, plain.buttonText), mine, under: primary ?? under)
        )
    }

    static func shape(_ design: EngageDesign?, _ style: InAppStyle) -> EngageShape {
        func n(_ v: CGFloat?, _ lo: CGFloat, _ hi: CGFloat) -> Double? { v.map { Double(min(hi, max(lo, $0))) } }
        return EngageShape(
            card: n(design?.radius ?? (style.radius == InAppStyle().radius ? nil : style.radius), 0, 64),
            button: n(design?.buttonRadius, 0, 64),
            buttonHeight: n(design?.buttonHeight, 24, 96),
            font: design?.font,
            headingFont: design?.headingFont,
            baseSize: n(design?.baseSize, 8, 32),
            space: n(design?.space, 2, 24)
        )
    }

    static func textScale(_ traits: UITraitCollection) -> Double {
        Double(UIFontMetrics(forTextStyle: .body).scaledValue(for: CGFloat(bodySize), compatibleWith: traits)) / bodySize
    }

    static func environment(_ size: CGSize, _ traits: UITraitCollection, tint: UIColor?, design: EngageDesign?, style: InAppStyle) -> EngageLookEnv {
        var env = EngageLookEnv(width: Double(size.width), height: Double(size.height))
        env.dark = dark(traits)
        env.highContrast = traits.accessibilityContrast == .high
        env.reducedMotion = UIAccessibility.isReduceMotionEnabled
        env.rtl = traits.layoutDirection == .rightToLeft
        env.textScale = textScale(traits)
        env.mappedLight = mapped(design, style, traits, dark: false)
        env.mappedDark = mapped(design, style, traits, dark: true)
        env.mapped = shape(design, style)
        env.auto = auto(traits, tint: tint)
        env.autoShape = EngageShape(baseSize: bodySize)
        return env
    }

    /// The app look to report, or nil when there is nothing to say. High contrast swaps the system colours, so nothing
    /// is read while it is on: the report must never tell which settings a person uses.
    static func appLook(_ traits: UITraitCollection, tint: UIColor?, design: EngageDesign?, style: InAppStyle) -> EngageAppLook? {
        guard traits.accessibilityContrast != .high else { return nil }
        // Sheets and elevated layers change the system colours; the report is about the app's base screen.
        let base = UITraitCollection(traitsFrom: [traits, UITraitCollection(userInterfaceLevel: .base)])
        let isDark = dark(base)
        let mine = mapped(design, style, base, dark: isDark)
        let theirs = auto(base, tint: tint)
        var sources: [String: String] = [:]
        func pick<T>(_ name: String, _ declared: T?, _ read: T?) -> T? {
            let value = declared ?? read
            if value != nil { sources[name] = declared != nil ? "mapped" : "auto" }
            return value
        }
        var colors: [String: String] = [:]
        colors["primary"] = pick("primary", mine.primary, theirs.primary)
        colors["onPrimary"] = pick("onPrimary", mine.onPrimary, theirs.onPrimary)
        colors["surface"] = pick("surface", mine.surface, theirs.surface)
        colors["onSurface"] = pick("onSurface", mine.onSurface, theirs.onSurface)
        colors["onSurfaceMuted"] = pick("onSurfaceMuted", mine.onSurfaceMuted, theirs.onSurfaceMuted)
        colors["outline"] = pick("outline", mine.outline, theirs.outline)
        colors["error"] = pick("error", nil, hex(.systemRed, base, under: theirs.surface))
        guard !colors.isEmpty else { return nil }
        let declared = shape(design, style)
        return EngageAppLook(
            light: isDark ? nil : colors,
            dark: isDark ? colors : nil,
            family: pick("family", declared.font, nil),
            headingFamily: pick("headingFamily", declared.headingFont, nil),
            baseSize: pick("baseSize", declared.baseSize, bodySize),
            card: pick("card", declared.card, nil),
            button: pick("button", declared.button, nil),
            buttonHeight: pick("height", declared.buttonHeight, nil),
            sources: sources
        )
    }

    /// Sends the look of the app's window when it changed. Reading it never gets in the app's way.
    static func report(_ engage: FtEngage, window: UIWindow?, design: EngageDesign?, style: InAppStyle) {
        guard engage.config.shareDesign, let window,
              let look = appLook(window.traitCollection, tint: window.tintColor, design: design, style: style) else { return }
        Task { await engage.reportAppLook(look) }
    }
}
#endif
