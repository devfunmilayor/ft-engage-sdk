import Foundation

/// What a tap in an in-app message (or a push, link or chat) asks the app to do. The same actions exist on every
/// platform; the SDK handles `close`, `page`, `copy` and `track` itself and offers the rest to your handler first.
public enum EngageAction: Sendable, Equatable {
    /// Open one of the app's own screens, such as route `/transfer/:id` with `params["id"]`.
    case openScreen(route: String, params: [String: String])
    /// Open a web page in the browser.
    case openUrl(URL)
    /// Open a link that belongs to another app or to this one (`myapp://topup`).
    case deepLink(URL)
    case close
    /// Ask for permission to send notifications.
    case pushPermission
    /// Open the support chat.
    case openChat
    /// Record an event with this name.
    case track(event: String)
    /// Put this text on the clipboard.
    case copy(String)
    /// Go to this page (counting from 0) of a carousel.
    case page(Int)

    static func parse(_ raw: Any) -> EngageAction? {
        guard let j = raw as? [String: Any], let type = j["type"] as? String else { return nil }
        func url(_ key: String) -> URL? {
            guard let s = j[key] as? String, s.count <= 1024, let u = URL(string: s), let scheme = u.scheme, !scheme.isEmpty else { return nil }
            return u
        }
        switch type {
        case "openScreen":
            guard let route = j["route"] as? String, route.hasPrefix("/"), route.count <= 200 else { return nil }
            return .openScreen(route: route, params: (j["params"] as? [String: Any])?.compactMapValues { $0 as? String } ?? [:])
        case "openUrl": return url("url").map(EngageAction.openUrl)
        case "deepLink": return url("url").map(EngageAction.deepLink)
        case "close": return .close
        case "pushPermission": return .pushPermission
        case "openChat": return .openChat
        case "track": return (j["event"] as? String).map { .track(event: $0) }
        case "copy": return (j["value"] as? String).map(EngageAction.copy)
        case "page": return (j["page"] as? Int).flatMap { (0...4).contains($0) ? .page($0) : nil }
        default: return nil
        }
    }

    /// True for actions that take the person to another place, which also closes the message.
    var navigates: Bool {
        switch self {
        case .openScreen, .openUrl, .deepLink, .openChat: return true
        default: return false
        }
    }

    /// Links that run code in a web view or carry data are never opened.
    static func safe(_ url: URL) -> Bool { !["javascript", "data", "file"].contains(url.scheme?.lowercased() ?? "") }
}

/// One of the app's own screens, told to FT.Engage so every button and link can pick it from a list.
public struct EngageScreen: Sendable, Equatable {
    public let route: String
    public let name: String
    public init(route: String, name: String) {
        self.route = route
        self.name = name
    }

    static let pattern = "^/[A-Za-z0-9/_:.-]{0,199}$"
    var valid: Bool {
        route.range(of: Self.pattern, options: .regularExpression) != nil && !name.trimmingCharacters(in: .whitespaces).isEmpty && name.count <= 80
    }
}

public enum InAppButtonStyle: String, Sendable { case primary, secondary, text }
public enum InAppAlign: String, Sendable { case start, center, end, justify }

/// Where one block sits, used by designs that match your app.
public struct InAppBlockLayout: Sendable, Equatable {
    public let align: InAppAlign?
    /// Neighbouring blocks with the same number sit side by side.
    public let row: Int?
    /// How the block's words are set, or nil for your app's own look.
    public let font: InAppFont?
    /// This block's own size, or nil to draw it as usual.
    public let box: InAppBlockBox?
    public init(align: InAppAlign? = nil, row: Int? = nil, font: InAppFont? = nil, box: InAppBlockBox? = nil) {
        self.box = box
        self.font = font
        self.align = align
        self.row = row
    }

    static func parse(_ raw: Any, _ block: InAppBlock) -> InAppBlockLayout {
        let j = raw as? [String: Any]
        var align = (j?["align"] as? String).flatMap(InAppAlign.init(rawValue:))
        if align == .justify, case .text = block {} else if align == .justify { align = nil }
        let row = EngageJSON.integer(j?["row"]).flatMap { (1...12).contains($0) ? $0 : nil }
        var font = InAppFont.parse(j?["font"])
        switch block {
        case .image, .divider, .spacer: font = nil
        default: break
        }
        return InAppBlockLayout(align: align, row: row, font: font, box: InAppBlockBox.parse(j?["box"]))
    }
}

/// Colours a design uses in dark mode. Each pair is there whole or not at all.
public struct InAppDarkColors: Sendable, Equatable {
    public var background: String?
    public var text: String?
    public var accent: String?
    public var buttonText: String?
}

/// Numbers from JSON, without taking `true` for 1.
enum EngageJSON {
    static func integer(_ raw: Any?) -> Int? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue == n.doubleValue.rounded() else { return nil }
        return Int(exactly: n.doubleValue)
    }
}
public enum InAppImageAspect: String, Sendable { case wide, square, tall, fit }

public struct InAppHotspot: Sendable, Equatable {
    public let x: Double, y: Double, w: Double, h: Double
    public let label: String?
    public let actions: [EngageAction]
}

public enum InAppBlock: Sendable, Equatable {
    case heading(String)
    case text(String)
    case image(url: URL, alt: String?, aspect: InAppImageAspect, hotspots: [InAppHotspot])
    case button(label: String, style: InAppButtonStyle, actions: [EngageAction])
    case divider
    case spacer(Int)
    case rating(emoji: Bool, event: String?, label: String?)
    case countdown(until: Date, label: String?)
    case code(String, label: String?)

    static func parse(_ raw: Any) -> InAppBlock? {
        guard let j = raw as? [String: Any], let type = j["type"] as? String else { return nil }
        let label = (j["label"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        func actions(_ any: Any?) -> [EngageAction] { ((any as? [Any]) ?? []).prefix(3).compactMap(EngageAction.parse) }
        switch type {
        case "heading": return (j["text"] as? String).map(InAppBlock.heading)
        case "text": return (j["text"] as? String).map(InAppBlock.text)
        case "image":
            guard let s = j["url"] as? String, let url = URL(string: s), url.scheme == "https", !(url.host ?? "").isEmpty else { return nil }
            let spots: [InAppHotspot] = ((j["hotspots"] as? [Any]) ?? []).prefix(4).compactMap { r in
                guard let h = r as? [String: Any], let x = (h["x"] as? NSNumber)?.doubleValue, let y = (h["y"] as? NSNumber)?.doubleValue,
                      let w = (h["w"] as? NSNumber)?.doubleValue, let ht = (h["h"] as? NSNumber)?.doubleValue else { return nil }
                let acts = actions(h["actions"])
                return acts.isEmpty ? nil : InAppHotspot(x: x, y: y, w: w, h: ht, label: (h["label"] as? String).flatMap { $0.isEmpty ? nil : $0 }, actions: acts)
            }
            return .image(url: url, alt: (j["alt"] as? String).flatMap { $0.isEmpty ? nil : $0 }, aspect: (j["aspect"] as? String).flatMap(InAppImageAspect.init(rawValue:)) ?? .wide, hotspots: spots)
        case "button":
            guard let text = j["label"] as? String, !text.isEmpty else { return nil }
            let acts = actions(j["actions"])
            return acts.isEmpty ? nil : .button(label: text, style: (j["style"] as? String).flatMap(InAppButtonStyle.init(rawValue:)) ?? .primary, actions: acts)
        case "divider": return .divider
        case "spacer": return .spacer(min(48, max(4, (j["size"] as? Int) ?? 12)))
        case "rating": return .rating(emoji: j["kind"] as? String == "emoji", event: j["event"] as? String, label: label)
        case "countdown":
            guard let s = j["until"] as? String, let date = ISO8601DateFormatter.engage.date(from: s) ?? ISO8601DateFormatter().date(from: s) else { return nil }
            return .countdown(until: date, label: label)
        case "code": return (j["code"] as? String).flatMap { $0.isEmpty ? nil : $0 }.map { .code($0, label: label) }
        default: return nil
        }
    }
}

/// Colours and behaviour a message sets for itself. Anything it leaves out comes from your `InAppStyle`.
public struct InAppDesignStyle: Sendable, Equatable {
    public var background: String?
    public var text: String?
    public var accent: String?
    public var buttonText: String?
    public var radius: Int?
    public var overlay: Double?
    public var dismissOnTapOutside: Bool?
    public var closeButton: Bool?
    public var animation: String?
    public var dark: InAppDarkColors?

    static func parse(_ raw: Any?) -> InAppDesignStyle {
        guard let j = raw as? [String: Any] else { return InAppDesignStyle() }
        func hex(_ k: String) -> String? {
            guard let s = j[k] as? String, s.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else { return nil }
            return s
        }
        var style = InAppDesignStyle(
            background: hex("background"), text: hex("text"), accent: hex("accent"), buttonText: hex("buttonText"),
            radius: (j["radius"] as? Int).map { min(32, max(0, $0)) }, overlay: (j["overlay"] as? NSNumber).map { min(0.9, max(0, $0.doubleValue)) },
            dismissOnTapOutside: j["dismissOnTapOutside"] as? Bool, closeButton: j["closeButton"] as? Bool,
            animation: (j["animation"] as? String).flatMap { ["fade", "slide", "pop", "none"].contains($0) ? $0 : nil }
        )
        style.dark = dark(j["dark"])
        return style
    }

    private static func dark(_ raw: Any?) -> InAppDarkColors? {
        guard let j = raw as? [String: Any] else { return nil }
        func pair(_ a: String, _ b: String) -> (String?, String?) {
            guard let x = EngageColorMath.parse(j[a] as? String), let y = EngageColorMath.parse(j[b] as? String) else { return (nil, nil) }
            return (x, y)
        }
        let surface = pair("background", "text"), brand = pair("accent", "buttonText")
        let colors = InAppDarkColors(background: surface.0, text: surface.1, accent: brand.0, buttonText: brand.1)
        return colors == InAppDarkColors() ? nil : colors
    }
}

/// The version 2 look of a message: a layout, pages of blocks, style and actions. Older messages have none.
public struct InAppDesign: Sendable, Equatable {
    public enum Layout: String, Sendable { case modal, banner, sheet, fullscreen, carousel, image, custom }
    public let layout: Layout
    public let position: InAppPosition?
    public let pages: [[InAppBlock]]
    public let style: InAppDesignStyle
    /// For `custom`: the payload your app draws, kept as JSON so the message stays `Equatable`.
    let customJSON: String?
    /// 1 when the message is designed to match your app. Nil draws it as it was saved.
    public var adapt: Int?
    /// Alignment and columns, per page and block, in the order of `pages`.
    public var blockLayouts: [[InAppBlockLayout]] = []
    /// The size chosen in the console. Nil draws the message at its usual size.
    public var size: InAppSize?

    public func blockLayout(_ page: Int, _ block: Int) -> InAppBlockLayout {
        page < blockLayouts.count && block < blockLayouts[page].count ? blockLayouts[page][block] : InAppBlockLayout()
    }

    /// The payload for a custom layout.
    public var custom: [String: Any]? {
        customJSON.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    static func parse(_ raw: Any?) -> InAppDesign? {
        guard let j = raw as? [String: Any], let layout = (j["layout"] as? String).flatMap(Layout.init(rawValue:)), let rawPages = j["pages"] as? [Any] else { return nil }
        let read: [[(InAppBlock, InAppBlockLayout)]] = rawPages.prefix(5).compactMap { page in
            guard let blocks = (page as? [String: Any])?["blocks"] as? [Any] else { return nil }
            let parsed = blocks.prefix(12).compactMap { raw in InAppBlock.parse(raw).map { ($0, InAppBlockLayout.parse(raw, $0)) } }
            return parsed.isEmpty ? nil : parsed
        }
        let pages = read.map { $0.map(\.0) }
        guard !pages.isEmpty else { return nil }
        let custom = (j["custom"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]) }.flatMap { String(data: $0, encoding: .utf8) }
        return InAppDesign(
            layout: layout, position: (j["position"] as? String).flatMap(InAppPosition.init(rawValue:)), pages: pages,
            style: InAppDesignStyle.parse(j["style"]), customJSON: custom,
            adapt: EngageJSON.integer(j["adapt"]) == 1 ? 1 : nil, blockLayouts: read.map { $0.map(\.1) }, size: InAppSize.parse(j["size"])
        )
    }
}
