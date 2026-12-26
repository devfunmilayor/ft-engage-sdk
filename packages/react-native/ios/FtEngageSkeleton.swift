// A copy of the iOS SDK's Skeleton.swift. Change the two together.
import Foundation

/// What a hidden area was, so replay can draw a placeholder of its shape.
enum MaskKind: String, Sendable {
    case text, amount, field, card, keypad, surface, image
}

/// The placeholder drawn over one hidden area, in frame pixels. It carries no text and no length: hidden text and
/// amounts get a fixed width.
struct MaskShape: Sendable, Equatable {
    let kind: MaskKind
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    let radius: Int

    var wire: [String: Any] { ["k": kind.rawValue, "x": x, "y": y, "w": width, "h": height, "r": radius] }
}

/// The placeholder for an area in frame pixels, where `scale` is frame pixels for each point.
func maskShape(_ kind: MaskKind, _ area: CGRect, radius: CGFloat = 0, scale: CGFloat = 1) -> MaskShape {
    var x = area.minX, y = area.minY, w = area.width, h = area.height, r = radius * scale
    if kind == .text || kind == .amount {
        h = min(area.height, max(8 * scale, min(18 * scale, area.height * 0.62)))
        y = area.minY + (area.height - h) / 2
        if kind == .amount {
            w = min(area.width, (area.height < 28 * scale ? 72 : 128) * scale)
            r = min(6 * scale, h / 2)
        } else {
            w = min(area.width, 80 * scale)
            r = h / 2
        }
    }
    let width = max(1, Int(w.rounded()))
    let height = max(1, Int(h.rounded()))
    let corner = max(0, Int(min(r, min(w, h) / 2).rounded()))
    return MaskShape(kind: kind, x: max(0, Int(x.rounded())), y: max(0, Int(y.rounded())), width: width, height: height, radius: corner)
}

private let amountPatterns = "(?i)(?:[₦$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\b)\\s?-?\\d[\\d,]*(?:\\.\\d+)?(?:\\s?[kmb]\\b)?"
    + "|(?<![\\d.,])\\d[\\d,]*(?:\\.\\d+)?\\s?(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\b"
    + "|(?<![\\d.,])\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?(?![\\d,])"
    + "|(?<![\\d.,/:-])\\d+\\.\\d{2}(?![\\d./])"

/// The amounts of money in `text`.
func amountSpans(_ text: String) -> [Range<String.Index>] {
    guard let regex = try? NSRegularExpression(pattern: amountPatterns) else { return [] }
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
}

/// Whether a field with these words holds money.
func amountLabel(_ label: String) -> Bool {
    label.range(of: "\\b(?:amount|balance|salary|income)\\b", options: [.regularExpression, .caseInsensitive]) != nil
}

#if canImport(UIKit)
import UIKit

/// One area to hide, in window points.
struct MaskArea {
    let rect: CGRect
    let kind: MaskKind
    var radius: CGFloat = 8
}

/// The colour around `area`, read only from pixels outside every hidden area. All in pixels.
private func surfaceColour(_ pixels: [UInt8], _ width: Int, _ height: Int, _ area: CGRect, _ all: [CGRect]) -> [CGFloat] {
    var found: [[UInt8]] = [[], [], []]
    func take(_ x: CGFloat, _ y: CGFloat) {
        guard x >= 0, y >= 0, Int(x) < width, Int(y) < height, !all.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) else { return }
        let i = (Int(y) * width + Int(x)) * 4
        for c in 0..<3 { found[c].append(pixels[i + c]) }
    }
    for n in 0...12 {
        let x = area.minX + area.width * CGFloat(n) / 12
        let y = area.minY + area.height * CGFloat(n) / 12
        take(x, area.minY - 3)
        take(x, area.maxY + 3)
        take(area.minX - 3, y)
        take(area.maxX + 3, y)
    }
    guard !found[0].isEmpty else { return [0.95, 0.95, 0.95] }
    return found.map { CGFloat($0.sorted()[$0.count / 2]) / 255 }
}

private struct Ink {
    let base: UIColor
    let light: UIColor
    let line: UIColor
    let mark: UIColor

    init(_ s: [CGFloat]) {
        let linear = s.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        let dark = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2] < 0.35
        let ink: CGFloat = dark ? 1 : 0
        func mix(_ t: CGFloat) -> UIColor { UIColor(red: s[0] + (ink - s[0]) * t, green: s[1] + (ink - s[1]) * t, blue: s[2] + (ink - s[2]) * t, alpha: 1) }
        base = mix(dark ? 0.13 : 0.11)
        light = mix(dark ? 0.24 : 0.04)
        line = mix(dark ? 0.20 : 0.16)
        mark = mix(dark ? 0.50 : 0.42)
    }
}

private func rounded(_ rect: CGRect, _ radius: CGFloat, _ colour: UIColor) {
    colour.setFill()
    UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
}

private func draw(_ shape: MaskShape, _ ink: Ink, _ scale: CGFloat) {
    let box = CGRect(x: shape.x, y: shape.y, width: shape.width, height: shape.height)
    let r = CGFloat(shape.radius)
    let bar = min(box.height * 0.3, 12 * scale)
    func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { rounded(CGRect(x: x, y: y, width: w, height: h), h / 2, ink.base) }
    switch shape.kind {
    case .field:
        rounded(box, r, ink.light)
        let border = UIBezierPath(roundedRect: box.insetBy(dx: scale / 2, dy: scale / 2), cornerRadius: r)
        border.lineWidth = scale
        ink.line.setStroke()
        border.stroke()
        pill(box.minX + 12 * scale, box.midY - bar / 2, box.width * 0.4, bar)
    case .card:
        let group = box.width / 4.75
        for i in 0..<4 { pill(box.minX + CGFloat(i) * group * 1.25, box.minY, group, box.height) }
    case .keypad:
        rounded(box, r, ink.light)
        let cell = CGSize(width: box.width / 3, height: box.height / 4)
        let dot = min(min(cell.width, cell.height) * 0.25, 14 * scale)
        for i in 0..<12 {
            let at = CGPoint(x: box.minX + (CGFloat(i % 3) + 0.5) * cell.width, y: box.minY + (CGFloat(i / 3) + 0.5) * cell.height)
            rounded(CGRect(x: at.x - dot, y: at.y - dot, width: dot * 2, height: dot * 2), dot, ink.base)
        }
    case .surface, .image:
        rounded(box, r, ink.light)
        if box.height >= 56 * scale {
            pill(box.minX + box.width * 0.2, box.midY - bar, box.width * 0.6, bar * 0.8)
            pill(box.minX + box.width * 0.3, box.midY + bar * 0.4, box.width * 0.4, bar * 0.8)
        }
    case .text, .amount:
        rounded(box, r, ink.base)
    }
    guard box.height >= 14 * scale, box.width >= 56 * scale else { return }
    let at = CGPoint(x: box.maxX - 10 * scale, y: box.minY + 7 * scale)
    rounded(CGRect(x: at.x - 3.5 * scale, y: at.y - 1.25 * scale, width: 7 * scale, height: 5.5 * scale), scale, ink.mark)
    let arc = UIBezierPath(arcCenter: CGPoint(x: at.x, y: at.y - 1.2 * scale), radius: 2.2 * scale, startAngle: .pi, endAngle: 0, clockwise: true)
    arc.lineWidth = 1.2 * scale
    ink.mark.setStroke()
    arc.stroke()
}

/// The frame with every area covered by the colour around it and a placeholder drawn in its shape. Nothing under an
/// area survives. Nil when the picture cannot be read, so the frame is dropped.
func paintSkeletons(_ raw: UIImage, _ areas: [MaskArea], scale: CGFloat) -> (image: UIImage, shapes: [MaskShape])? {
    guard let cg = raw.cgImage else { return nil }
    let width = cg.width, height = cg.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    let covers = areas.map { CGRect(x: $0.rect.minX * scale, y: $0.rect.minY * scale, width: $0.rect.width * scale, height: $0.rect.height * scale) }
    let grown = covers.map { $0.insetBy(dx: -1, dy: -1).integral }
    let inks = grown.map { surfaceColour(pixels, width, height, $0, grown) }
    var shapes: [MaskShape] = []
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
        UIImage(cgImage: cg).draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        for (i, cover) in grown.enumerated() {
            UIColor(red: inks[i][0], green: inks[i][1], blue: inks[i][2], alpha: 1).setFill()
            ctx.fill(cover)
        }
        for (i, area) in areas.enumerated() {
            let shape = maskShape(area.kind, covers[i], radius: area.radius, scale: scale)
            draw(shape, Ink(inks[i]), scale)
            shapes.append(shape)
        }
    }
    return (image, shapes)
}
#endif
