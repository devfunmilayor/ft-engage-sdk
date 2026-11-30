import Foundation

private let email = try! NSRegularExpression(pattern: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
private let money = try! NSRegularExpression(pattern: "(?:[₦$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR)\\b)\\s?\\d[\\d,.]*(?:\\s\\d[\\d,.]*)*", options: .caseInsensitive)
private let digits = try! NSRegularExpression(pattern: "\\d(?:[\\d\\s,.\\-/]*\\d)?")
private let moneyDigits = try! NSRegularExpression(pattern: "\\d[\\d,.\\s]*")

private func replace(_ regex: NSRegularExpression, in text: String, with transform: (String) -> String) -> String {
    let ns = text as NSString
    var out = ""
    var last = 0
    for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
        out += transform(ns.substring(with: m.range))
        last = m.range.location + m.range.length
    }
    return out + ns.substring(from: last)
}

/// Masks emails, amounts of money and runs of four or more digits, the same way on every platform.
public func redactText(_ value: String, max: Int = 120) -> String? {
    let trimmed = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    if trimmed.isEmpty { return nil }
    var masked = replace(email, in: trimmed) { _ in "•••@•••" }
    masked = replace(money, in: masked) { m in
        guard let r = moneyDigits.firstMatch(in: m, range: NSRange(location: 0, length: (m as NSString).length)) else { return m }
        return (m as NSString).replacingCharacters(in: r.range, with: "•••")
    }
    masked = replace(digits, in: masked) { run in
        run.filter(\.isNumber).count >= 4 ? String(run.map { $0.isNumber ? "•" : $0 }) : run
    }
    return String(masked.prefix(max))
}
