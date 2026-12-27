import Foundation

/// A share of the safe screen, held between limits in points.
public struct InAppSizeAxis: Sendable, Equatable {
    public var pct: Int
    public var min: Int?
    public var max: Int?

    static func parse(_ raw: Any?, lowest: Int) -> InAppSizeAxis? {
        guard let j = raw as? [String: Any], let pct = InAppSize.whole(j["pct"], lowest, 100) else { return nil }
        return InAppSizeAxis(pct: pct, min: InAppSize.whole(j["min"], 44, 1200), max: InAppSize.whole(j["max"], 44, 1600))
    }

    func points(_ room: Int) -> Int {
        var v = Int((Double(room * pct) / 100 + 0.5).rounded(.down))
        if let low = min { v = Swift.max(v, low) }
        if let high = self.max { v = Swift.min(v, high) }
        return v
    }
}

public struct InAppSizeBox: Sendable, Equatable {
    public var width: InAppSizeAxis?
    public var height: InAppSizeAxis?
    public var radius: Int?
    public var padding: Int?
    public var position: String?
    public var fit: String?
    public var aspect: Double?

    var isEmpty: Bool { self == InAppSizeBox() }

    static func parse(_ raw: Any?) -> InAppSizeBox {
        guard let j = raw as? [String: Any] else { return InAppSizeBox() }
        let position = (j["position"] as? String).flatMap { ["top", "center", "bottom"].contains($0) ? $0 : nil }
        let fit = (j["fit"] as? String).flatMap { ["cover", "contain"].contains($0) ? $0 : nil }
        return InAppSizeBox(
            width: InAppSizeAxis.parse(j["width"], lowest: 20), height: InAppSizeAxis.parse(j["height"], lowest: 10),
            radius: InAppSize.whole(j["radius"], 0, 48), padding: InAppSize.whole(j["padding"], 0, 48),
            position: position, fit: fit, aspect: InAppSize.number(j["aspect"]).map { Swift.min(4, Swift.max(0.5, $0)) }
        )
    }

    func over(_ base: InAppSizeBox) -> InAppSizeBox {
        InAppSizeBox(
            width: width ?? base.width, height: height ?? base.height, radius: radius ?? base.radius, padding: padding ?? base.padding,
            position: position ?? base.position, fit: fit ?? base.fit, aspect: aspect ?? base.aspect
        )
    }
}

public struct InAppFrameSize: Sendable, Equatable {
    public var width: Int?
    public var height: Int?
    public var maxWidth: Int
    public var maxHeight: Int
    public var margin: Int
    public var radius: Int?
    public var padding: Int?
    public var position: String?
    public var fit: String?
    public var aspect: Double?
}

/// How big the console asked for a message to be. Held to the same fixtures as the other SDKs.
public struct InAppSize: Sendable, Equatable {
    public static let wideFrom = 600.0
    public var phone = InAppSizeBox()
    public var wide = InAppSizeBox()

    static func number(_ raw: Any?) -> Double? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    static func whole(_ raw: Any?, _ low: Int, _ high: Int) -> Int? {
        number(raw).map { Int(Swift.min(Double(high), Swift.max(Double(low), ($0 + 0.5).rounded(.down)))) }
    }

    static func parse(_ raw: Any?) -> InAppSize? {
        guard let j = raw as? [String: Any] else { return nil }
        let size = InAppSize(phone: InAppSizeBox.parse(j["phone"]), wide: InAppSizeBox.parse(j["wide"]))
        return size.phone.isEmpty && size.wide.isEmpty ? nil : size
    }

    func resolve(
        layout: String, width: Double, height: Double, safeTop: Double = 0, safeBottom: Double = 0,
        safeLeft: Double = 0, safeRight: Double = 0, textScale: Double = 1
    ) -> InAppFrameSize? {
        let box = width >= InAppSize.wideFrom ? wide.over(phone) : phone
        if box.isEmpty { return nil }
        let roomW = Int(Swift.max(0, width - safeLeft - safeRight))
        let roomH = Int(Swift.max(0, height - safeTop - safeBottom))
        let share = layout == "banner" ? 0.5 : layout == "sheet" ? 0.92 : 1.0
        let capH = Int(Double(roomH) * share)
        let w = box.width.map { Swift.min(roomW, Swift.max($0.points(roomW), Swift.min(200, roomW))) }
        let margin: Int
        if layout == "sheet" || layout == "fullscreen" { margin = 0 }
        else if let w { margin = Swift.min(16, (roomW - w) / 2) }
        else { margin = 16 }
        let h: Int? = box.height.map { axis in
            var v = axis.points(roomH)
            if layout != "image" { v = Int((Double(v) * Swift.min(2, Swift.max(1, textScale)) + 0.5).rounded(.down)) }
            let low = Swift.min(layout == "banner" ? 64 : 120, capH)
            return Swift.min(capH, roomH - margin * 2, Swift.max(v, low))
        }
        return InAppFrameSize(
            width: w, height: h, maxWidth: roomW, maxHeight: capH, margin: margin, radius: box.radius,
            padding: box.padding.map { Swift.min($0, (w ?? roomW) / 8) },
            position: layout == "sheet" || layout == "fullscreen" ? nil : box.position, fit: box.fit, aspect: box.aspect
        )
    }
}
