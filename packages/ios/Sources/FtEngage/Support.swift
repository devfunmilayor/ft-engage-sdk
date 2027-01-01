import Foundation

enum Ids {
    private static let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyz")
    static func random(_ n: Int) -> String { String((0..<n).map { _ in alphabet[Int.random(in: 0..<36)] }) }
    static func install() -> String { "inst_\(random(24))" }
    static func event() -> String { "evt_\(random(24))" }
    static func session() -> String { "s\(random(8))" }
    static func fnv(_ text: String) -> String {
        var hash: UInt32 = 0x811c9dc5
        for unit in text.utf16 { hash ^= UInt32(unit); hash = hash &* 0x01000193 }
        return String(format: "%08x", hash)
    }
}

/// The last few things the person did, attached to errors.
public final class Trail {
    private var steps: [String] = []
    private let size: Int
    public init(size: Int = 12) { self.size = size }
    public func add(_ step: String) {
        guard let clean = redactText(step, max: 60), steps.last != clean else { return }
        steps.append(clean)
        if steps.count > size { steps.removeFirst() }
    }
    public func describe() -> String? {
        var out = ""
        for step in steps.reversed() {
            let next = out.isEmpty ? step : "\(step) > \(out)"
            if next.count > 256 { break }
            out = next
        }
        return out.isEmpty ? nil : out
    }
    public func clear() { steps.removeAll() }
}

public struct LinkSource: Equatable {
    public let host: String?
    public let source: String?
    public let medium: String?
    public let campaign: String?
    public let clickIdType: String?
    public let referrer: String?
}

public let clickIds: [(String, String)] = [("fbclid", "meta"), ("ttclid", "tiktok"), ("ScCid", "snapchat"), ("sccid", "snapchat"), ("gclid", "google"), ("gbraid", "google"), ("wbraid", "google"), ("twclid", "x"), ("li_fat_id", "linkedin")]

/// Reads where a person came from out of the link that opened the app.
public func readLink(_ link: URL) -> LinkSource? {
    guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return nil }
    let items = parts.queryItems ?? []
    func value(_ k: String) -> String? { items.first { $0.name == k }?.value.flatMap { $0.isEmpty ? nil : $0 } }
    func clean(_ v: String?) -> String? { v.flatMap { $0.range(of: "^[A-Za-z0-9_.-]{1,64}$", options: .regularExpression) != nil ? $0 : nil } }
    var keep = URLComponents()
    var kept: [URLQueryItem] = []
    for k in ["utm_source", "utm_medium", "utm_campaign", "utm_content", "utm_term"] { if let v = value(k) { kept.append(URLQueryItem(name: k, value: String(v.prefix(100)))) } }
    var type: String?
    for (k, network) in clickIds where type == nil { if let v = value(k) { type = network; kept.append(URLQueryItem(name: k, value: String(v.prefix(500)))) } }
    let source = clean(value("utm_source")) ?? type
    if source == nil && type == nil { return nil }
    keep.queryItems = kept
    return LinkSource(host: parts.host, source: source, medium: clean(value("utm_medium")) ?? (type != nil ? "paid" : nil), campaign: clean(value("utm_campaign")), clickIdType: type, referrer: keep.percentEncodedQuery.map { String($0.prefix(1000)) })
}

private func messageParts(_ text: String) -> [String] {
    var parts: [String] = []
    var rest = Substring(text)
    while rest.count > 256 && parts.count < 2 {
        let head = rest.prefix(257)
        let cut = head.lastIndex(of: " ").flatMap { $0 > head.startIndex ? $0 : nil } ?? rest.index(rest.startIndex, offsetBy: 256)
        parts.append(String(rest[..<cut]))
        rest = rest[cut...].drop(while: { $0 == " " })
    }
    parts.append(String(rest.prefix(256)))
    return parts
}

/// An uncaught error turned into `app.error` properties.
public func errorProps(type: String, message: String, stack: [String], fatal: Bool, trail: String?, source: String) -> [String: Any] {
    let frames = stack.compactMap { line -> String? in
        let skip = ["FtEngage", "libsystem", "libdyld", "CoreFoundation", "UIKitCore", "GraphicsServices", "libswift"]
        if skip.contains(where: { line.contains($0) }) { return nil }
        let parts = line.split(separator: " ", omittingEmptySubsequences: true)
        return parts.count >= 4 ? parts[3...].joined(separator: " ") : nil
    }.prefix(5)
    let joined = String(frames.joined(separator: " < ").prefix(256))
    let full = redactText(hideNames(message), max: 768) ?? type
    var props: [String: Any] = [
        "type": String(type.prefix(120)),
        "signature": Ids.fnv("\(type)@\(frames.first ?? message)"),
        "fatal": fatal,
        "source": source,
    ]
    for (i, part) in messageParts(full).enumerated() { props[i == 0 ? "message" : "message_\(i + 1)"] = part }
    if !joined.isEmpty { props["frames"] = joined }
    if let trail { props["trail"] = trail }
    return props
}
