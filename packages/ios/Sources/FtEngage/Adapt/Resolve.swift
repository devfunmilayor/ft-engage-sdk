import Foundation

/// WCAG colour arithmetic on `#RRGGBB`, with integer mixing so every language gets the same colour.
enum EngageColorMath {
    static func channels(_ hex: String) -> [Int] {
        let n = Int(hex.dropFirst(), radix: 16) ?? 0
        return [(n >> 16) & 255, (n >> 8) & 255, n & 255]
    }

    static func hex(_ rgb: [Int]) -> String { String(format: "#%02X%02X%02X", rgb[0], rgb[1], rgb[2]) }

    private static func channel(_ v: Int) -> Double {
        let s = Double(v) / 255
        return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
    }

    private static func luminance(_ hex: String) -> Double {
        let c = channels(hex)
        return 0.2126 * channel(c[0]) + 0.7152 * channel(c[1]) + 0.0722 * channel(c[2])
    }

    static func contrast(_ a: String, _ b: String) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    static func mix(_ from: String, _ to: String, _ k: Int, _ steps: Int) -> String {
        let other = channels(to)
        return hex(channels(from).enumerated().map { i, v in (v * (steps - k) + other[i] * k + steps / 2) / steps })
    }

    static func parse(_ raw: String?) -> String? {
        guard let raw, raw.utf8.count == 7, raw.hasPrefix("#"), raw.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
        return raw.uppercased()
    }

    static func ensure(_ fg: String, on bg: String, _ min: Double) -> String {
        if contrast(fg, bg) >= min { return fg.uppercased() }
        let pole = contrast("#000000", bg) >= contrast("#FFFFFF", bg) ? "#000000" : "#FFFFFF"
        for k in 1...16 {
            let c = mix(fg, pole, k, 16)
            if contrast(c, bg) >= min { return c }
        }
        return pole
    }
}

/// How an adaptive design is drawn here, or nil for a design saved without `adapt: 1`: draw it as before.
func resolveLook(_ design: InAppDesign, _ env: EngageLookEnv) -> EngageLook? {
    guard design.adapt == 1 else { return nil }
    let (colors, primaryOutline) = resolveColors(design, env)
    let frame = resolveFrame(design, env)
    let (mapped, auto) = (env.mapped, env.autoShape)
    let family = mapped.font ?? auto.font
    return EngageLook(
        colors: colors,
        primaryOutline: primaryOutline,
        cardRadius: design.style.radius.map(Double.init) ?? mapped.card ?? auto.card ?? 16,
        buttonRadius: mapped.button ?? auto.button ?? 10,
        buttonHeight: max(44, mapped.buttonHeight ?? auto.buttonHeight ?? 48),
        font: family,
        headingFont: mapped.headingFont ?? auto.headingFont ?? family,
        baseSize: mapped.baseSize ?? auto.baseSize ?? 14,
        space: mapped.space ?? auto.space ?? 8,
        frame: frame,
        pages: resolvePages(design, frame),
        motion: env.reducedMotion ? "none" : (design.style.animation ?? "pop"),
        rtl: env.rtl,
        textScale: min(env.textScale, 2),
        dark: env.dark
    )
}

private func resolveColors(_ design: InAppDesign, _ env: EngageLookEnv) -> (EngageColors, Bool) {
    let dark = env.dark, forced = env.forcedColors
    let s = design.style
    let d = dark ? s.dark : nil
    let surfacePair = d?.background != nil ? (d?.background, d?.text) : (s.background, s.text)
    let brandPair = d?.accent != nil ? (d?.accent, d?.buttonText) : (s.accent, s.buttonText)
    func ask(_ raw: String?) -> String? { forced ? nil : EngageColorMath.parse(raw) }
    let askSurface = ask(surfacePair.0), askText = ask(surfacePair.1), askAccent = ask(brandPair.0), askOnAccent = ask(brandPair.1)
    let layers = forced ? [env.system] : [dark ? env.mappedDark : env.mappedLight, env.auto]
    func first(_ key: KeyPath<EngageScheme, String?>) -> String? { layers.lazy.compactMap { EngageColorMath.parse($0[keyPath: key]) }.first }

    let surface = askSurface ?? first(\.surface) ?? (dark ? "#16181D" : "#FFFFFF")
    var onSurface = askText ?? first(\.onSurface) ?? (dark ? "#F2F3F5" : "#14161C")
    let custom = askSurface != nil || askText != nil
    var muted = (custom ? nil : first(\.onSurfaceMuted)) ?? EngageColorMath.mix(surface, onSurface, 85, 100)
    let darkSurface = EngageColorMath.contrast(surface, "#000000") < EngageColorMath.contrast(surface, "#FFFFFF")
    let outline = (custom ? nil : first(\.outline)) ?? EngageColorMath.mix(surface, onSurface, darkSurface ? 18 : 16, 100)
    let primary = askAccent ?? first(\.primary) ?? "#5B5BF6"
    var onPrimary = askOnAccent ?? first(\.onPrimary) ?? "#FFFFFF"

    let text = env.highContrast ? 7.0 : 4.5
    let ui = env.highContrast ? 4.5 : 3.0
    var accentText = primary
    if !forced {
        onSurface = EngageColorMath.ensure(onSurface, on: surface, text)
        muted = EngageColorMath.ensure(muted, on: surface, text)
        onPrimary = EngageColorMath.ensure(onPrimary, on: primary, text)
        accentText = EngageColorMath.ensure(primary, on: surface, text)
    }
    return (
        EngageColors(surface: surface, onSurface: onSurface, muted: muted, outline: outline, primary: primary, onPrimary: onPrimary, accentText: accentText),
        EngageColorMath.contrast(primary, surface) < ui
    )
}

private func resolveFrame(_ design: InAppDesign, _ env: EngageLookEnv) -> EngageFrame {
    let window: EngageFrame.Window = env.width < 600 ? .compact : env.width < 840 ? .medium : .expanded
    let short = env.height < 480
    let layout = design.layout
    func fit(_ max: Double) -> Double { min(env.width - 32, max) }
    let expanded = window == .expanded

    var presentation = EngageFrame.Presentation.dialog
    var width = fit(window == .compact ? 420 : window == .medium ? 480 : 560)
    let position = design.position ?? (layout == .banner ? .top : layout == .sheet ? .bottom : .center)
    var place: EngageFrame.Place = position == .top ? .top : position == .bottom ? .bottom : .center
    switch layout {
    case .sheet:
        presentation = expanded ? .dialog : .sheet
        width = expanded ? fit(560) : window == .compact ? env.width : min(env.width, 560)
        place = expanded ? .center : .bottom
    case .fullscreen:
        presentation = expanded ? .dialog : .full
        width = expanded ? fit(720) : env.width
        place = .center
    case .banner:
        presentation = .banner
        width = window == .compact ? fit(.infinity) : fit(window == .medium ? 560 : 420)
        let bottom = !short && position == .bottom
        place = expanded ? (bottom ? .bottomEnd : .topEnd) : bottom ? .bottom : .top
    default:
        break
    }
    return EngageFrame(
        window: window,
        short: short,
        presentation: presentation,
        width: width,
        place: place,
        imageBeside: short && (layout == .modal || layout == .carousel || layout == .fullscreen),
        maxLines: short && layout == .banner ? 2 : nil,
        stackButtons: env.textScale >= 1.3
    )
}

private func resolvePages(_ design: InAppDesign, _ frame: EngageFrame) -> [EngagePageLook] {
    design.pages.enumerated().map { p, blocks in
        let layouts = blocks.indices.map { design.blockLayout(p, $0) }
        var groups: [[Int]] = []
        for i in blocks.indices {
            if let row = layouts[i].row, let last = groups.last, layouts[i - 1].row == row, last.count < 3 {
                groups[groups.count - 1].append(i)
            } else {
                groups.append([i])
            }
        }
        let rows = groups.map { g in
            EngageRow(blocks: g, stacked: g.count > 1 && frame.stackButtons && (frame.window == .compact || g.contains { i in
                if case .button = blocks[i] { return true }
                return false
            }))
        }
        return EngagePageLook(rows: rows, aligns: layouts.map(\.align))
    }
}
