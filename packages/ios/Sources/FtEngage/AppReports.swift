import Foundation

/// What this SDK draws, told to the server with the in-app feed: adaptive designs (1) and slots (2).
let inAppRenderer = 2

/// The brand-level colours, type and shape of one app, sent so the console can preview messages in them. It has no
/// field for anything about the person, their settings, their screen's size or what is on it.
public struct EngageAppLook: Sendable, Equatable {
    /// Colours by role (`primary`, `onPrimary`, `surface`, `onSurface`, `onSurfaceMuted`, `outline`, `error`) as `#RRGGBB`.
    public var light: [String: String]?
    public var dark: [String: String]?
    public var family: String?
    public var headingFamily: String?
    public var baseSize: Double?
    public var card: Double?
    public var button: Double?
    public var buttonHeight: Double?
    /// Where each value came from: `auto`, `mapped` or `default`.
    public var sources: [String: String] = [:]

    public init(
        light: [String: String]? = nil, dark: [String: String]? = nil, family: String? = nil, headingFamily: String? = nil,
        baseSize: Double? = nil, card: Double? = nil, button: Double? = nil, buttonHeight: Double? = nil, sources: [String: String] = [:]
    ) {
        self.light = light
        self.dark = dark
        self.family = family
        self.headingFamily = headingFamily
        self.baseSize = baseSize
        self.card = card
        self.button = button
        self.buttonHeight = buttonHeight
        self.sources = sources
    }

    /// The look part of the body of `POST /v1/app-look`, or nil with no colour to report.
    func body(light: [String: String]?, dark: [String: String]?) -> [String: Any]? {
        guard light?.isEmpty == false || dark?.isEmpty == false else { return nil }
        func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, (v * 10).rounded() / 10)) }
        func name(_ s: String?) -> String? { s.flatMap { $0.range(of: "^[A-Za-z0-9 _-]{1,64}$", options: .regularExpression) != nil ? $0 : nil } }
        var body: [String: Any] = ["v": 1, "schemes": ["light": light as Any? ?? NSNull(), "dark": dark as Any? ?? NSNull()]]
        var type: [String: Any] = [:]
        type["family"] = name(family)
        type["headingFamily"] = name(headingFamily)
        type["baseSize"] = baseSize.map { clamp($0, 8, 32) }
        var shape: [String: Any] = [:]
        shape["card"] = card.map { clamp($0, 0, 64) }
        shape["button"] = button.map { clamp($0, 0, 64) }
        if !type.isEmpty { body["type"] = type }
        if !shape.isEmpty { body["shape"] = shape }
        if let buttonHeight { body["button"] = ["height": clamp(buttonHeight, 24, 96)] }
        if !sources.isEmpty { body["sources"] = sources }
        return body
    }
}

/// One slot as it is reported.
struct EngageSlotSeen: Equatable, Sendable {
    var id: String
    var screen: String?
    var width: Int?
    var height: Int?

    var json: [String: Any] {
        var j: [String: Any] = ["id": id]
        j["screen"] = screen
        j["width"] = width
        j["height"] = height
        return j
    }

    static func load(_ raw: String?) -> [EngageSlotSeen] {
        let list = raw?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
        return list.compactMap { j in
            guard let id = j["id"] as? String, InAppEngine.isSlotId(id) else { return nil }
            return EngageSlotSeen(id: id, screen: j["screen"] as? String, width: j["width"] as? Int, height: j["height"] as? Int)
        }
    }

    static func save(_ list: [EngageSlotSeen]) -> String? {
        (try? JSONSerialization.data(withJSONObject: list.map(\.json), options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) }
    }
}
