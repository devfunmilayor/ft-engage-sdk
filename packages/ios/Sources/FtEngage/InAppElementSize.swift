import Foundation

/// The size asked for one block: width in points or as a share of its room, height in points, and the space above it.
public struct InAppElementBox: Sendable, Equatable {
    public var width: Int?
    public var widthPct: Int?
    public var height: Int?
    public var fit: String?
    public var gap: Int?

    var isEmpty: Bool { self == InAppElementBox() }

    static func parse(_ raw: Any?) -> InAppElementBox {
        guard let j = raw as? [String: Any] else { return InAppElementBox() }
        let width = InAppSize.whole(j["width"], 24, 1600)
        let fit = (j["fit"] as? String).flatMap { ["cover", "contain"].contains($0) ? $0 : nil }
        return InAppElementBox(
            width: width, widthPct: width == nil ? InAppSize.whole(j["widthPct"], 5, 100) : nil,
            height: InAppSize.whole(j["height"], 1, 1200), fit: fit, gap: InAppSize.whole(j["gap"], 0, 64)
        )
    }

    func over(_ base: InAppElementBox) -> InAppElementBox {
        let own = width != nil || widthPct != nil
        return InAppElementBox(
            width: own ? width : base.width, widthPct: own ? widthPct : base.widthPct,
            height: height ?? base.height, fit: fit ?? base.fit, gap: gap ?? base.gap
        )
    }
}

public struct InAppElementSize: Sendable, Equatable {
    public var width: Int?
    public var height: Int?
    public var fit: String?
    public var gap: Int?
}

/// One block's sizes for phones and wide windows. Held to the same fixtures as the other SDKs.
public struct InAppBlockBox: Sendable, Equatable {
    public var phone: InAppElementBox
    public var wide: InAppElementBox

    static let words: Set<String> = ["heading", "text", "button", "rating", "countdown", "code"]

    static func parse(_ raw: Any?) -> InAppBlockBox? {
        guard let j = raw as? [String: Any] else { return nil }
        let box = InAppBlockBox(phone: .parse(j["phone"]), wide: .parse(j["wide"]))
        return box.phone.isEmpty && box.wide.isEmpty ? nil : box
    }

    public func box(for windowWidth: Double) -> InAppElementBox {
        windowWidth >= Double(InAppSize.wideFrom) ? wide.over(phone) : phone
    }

    /// Never wider than `room`; a picture narrowed by it keeps its shape; words grow with the text size, up to twice.
    public func resolve(type: String, windowWidth: Double, room: Double, textScale: Double = 1) -> InAppElementSize? {
        let own = box(for: windowWidth)
        if own.isEmpty { return nil }
        let space = Swift.max(0, Int(room.rounded(.down)))
        let asked = own.width ?? own.widthPct.map { Int((Double(space * $0) / 100 + 0.5).rounded(.down)) }
        let width = asked.map { Swift.max(Swift.min($0, space), Swift.min(24, space)) }
        var height = own.height
        if let chosen = height {
            var tall = chosen
            if type == "image", let asked, let width, width < asked {
                tall = Swift.max(1, Int((Double(chosen) * Double(width) / Double(asked) + 0.5).rounded(.down)))
            }
            if Self.words.contains(type) { tall = Int((Double(tall) * Swift.min(2, Swift.max(1, textScale)) + 0.5).rounded(.down)) }
            height = tall
        }
        return InAppElementSize(width: width, height: height, fit: own.fit, gap: own.gap)
    }
}
