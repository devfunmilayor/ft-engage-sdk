import Foundation

private func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
    try! NSRegularExpression(pattern: pattern, options: options)
}

private let word = regex("\\p{L}[\\p{L}\\p{M}'’]*")
private let cased = regex("[\\p{Lu}\\p{Lt}\\p{Lo}]")
private let initial = regex("^[A-Z]$")
private let ending = regex("'(s|re|ve|ll|d|t|m)$")
private let street = regex("\\b\\d+[a-z]?\\b[,./-]?\\s*(?:[\\p{L}\\p{M}'’.-]+[\\s,]+){0,4}?(?:street|str|st|road|rd|avenue|ave|crescent|boulevard|blvd|expressway|highway)\\b", .caseInsensitive)
private let namedPlace = regex("\\b\\d+[A-Za-z]?\\b[,./-]?\\s*(?:\\p{Lu}[\\p{L}\\p{M}'’.-]*[\\s,]+){1,4}(?:Close|CLOSE|Lane|LANE|Drive|DRIVE|Way|WAY|Court|COURT|Estate|ESTATE|Layout|LAYOUT|Place|PLACE|Terrace|TERRACE)\\b")
private let unit = regex("\\b(?:p\\.?\\s?o\\.?\\s?box|pmb)\\s*\\d|\\b(?:plot|flat|block|house|apartment|apt|suite)\\s*\\d+[a-z]?\\b[,\\s]+\\p{L}", .caseInsensitive)

private func found(_ regex: NSRegularExpression, in text: String) -> Bool {
    regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
}

/// Whether screen text reads like a street or postal address.
public func looksLikeAddress(_ value: String) -> Bool {
    let text = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    return found(street, in: text) || found(namedPlace, in: text) || found(unit, in: text)
}

private func cover(_ text: String, dated: Bool) -> String {
    let out = NSMutableString(string: text)
    for match in word.matches(in: text, range: NSRange(location: 0, length: out.length)).reversed() {
        let piece = (text as NSString).substring(with: match.range)
        if !found(cased, in: piece) || found(initial, in: piece) { continue }
        let lower = piece.lowercased().replacingOccurrences(of: "’", with: "'")
        let base = ending.stringByReplacingMatches(in: lower, range: NSRange(location: 0, length: (lower as NSString).length), withTemplate: "")
        if screenWords.contains(base) || (dated && screenMonths.contains(base)) { continue }
        out.replaceCharacters(in: match.range, with: String(repeating: "•", count: piece.unicodeScalars.count))
    }
    return out as String
}

/// Text read off a screen, ready to leave the device. An address is dropped whole. Any capitalised word that is not a
/// common interface word is covered, so a person's name on its own never leaves. Then the usual masking applies.
public func screenText(_ value: String, max: Int = 120, names: ((String) -> String)? = nil) -> String? {
    if looksLikeAddress(value) { return "•••" }
    let named = names?(value) ?? hideNames(value)
    return redactText(named, max: max).map { cover($0, dated: value.contains(where: \.isNumber)) }
}

/// `value` as it may be sent: `screenText` when `strict`, otherwise names, emails, money and long numbers masked.
public func shownText(_ value: String, strict: Bool, max: Int = 120, names: ((String) -> String)? = nil) -> String? {
    if strict { return screenText(value, max: max, names: names) }
    return redactText(names?(value) ?? hideNames(value), max: max)
}
