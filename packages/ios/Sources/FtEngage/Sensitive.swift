import Foundation

/// What counts as sensitive on a recorded screen. Everything else is shown as it was: passwords, PINs, one-time codes,
/// card, account and identity numbers (BVN, NIN, SSN, SIN, passport), email addresses and phone numbers.
private let emailPattern = "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"
private let runPattern = "\\+?\\(?\\d(?:(?:[\\d ()\\-/.]|,(?=\\d{3}))*\\d)?"
private let datePattern = "^(?:\\d{4}[-/.]\\d{1,2}[-/.]\\d{1,2}|\\d{1,2}[-/.]\\d{1,2}[-/.]\\d{2,4})$"
private let moneyPattern = "(?:[₦$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\b)\\s?$"
private let amountPattern = "^(?:\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?|\\d+\\.\\d{1,2})$"
private let ssnPattern = "^\\d{3}[- ]\\d{2}[- ]\\d{4}$"
private let labelPattern = "pass[\\s_-]?(?:word|code|phrase)|\\bpin\\b|\\botp\\b|one.?time|(?:verification|security|auth\\w*|sms|reset|confirm\\w*)\\s?code|\\bcode sent|"
    + "\\bcvv\\b|\\bcvc\\b|card[\\s_-]?(?:number|no\\b)|expiry|expiration|account[\\s_-]?(?:number|no\\b)|\\biban\\b|routing|sort code|"
    + "\\bbvn\\b|\\bnin\\b|\\bssn\\b|social\\s(?:security|insurance)|\\bsin\\b|national\\s?(?:id|identity|insurance)|"
    + "identi(?:ty|fication)\\s?(?:number|no\\b)|\\bid\\s?(?:number|no\\b)|passport|licen[cs]e\\s?(?:number|no\\b)|\\btax\\s?id|\\btin\\b|"
    + "voter|date of birth|\\bdob\\b|secret|e-?mail|phone|\\btel\\b|mobile\\s?(?:number|no\\b)"

private func found(_ pattern: String, in text: String) -> Bool {
    text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
}

private func ranges(_ pattern: String, in text: String) -> [Range<String.Index>] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
}

/// A run that is only dates, the hour after a date, and grouped amounts.
private func harmless(_ run: String) -> Bool {
    let parts = run.replacingOccurrences(of: "\\s+(?:[-–]\\s+)?", with: "\n", options: .regularExpression).components(separatedBy: "\n")
    guard parts.count > 1 else { return false }
    return parts.indices.allSatisfy { i in
        found(datePattern, in: parts[i]) || found(amountPattern, in: parts[i])
            || (i > 0 && found(datePattern, in: parts[i - 1]) && found("^\\d{1,2}$", in: parts[i]))
    }
}

public func sensitiveSpans(_ text: String) -> [Range<String.Index>] {
    var spans = ranges(emailPattern, in: text)
    for range in ranges(runPattern, in: text) {
        let run = String(text[range])
        if !found(ssnPattern, in: run) {
            if run.filter(\.isNumber).count < 6 || found(datePattern, in: run) || found(amountPattern, in: run) { continue }
            if harmless(run) || found(moneyPattern, in: String(text[..<range.lowerBound])) { continue }
        }
        spans.append(range)
    }
    return spans
}

private let secretWords = "\\bpin\\b|passcode|password|\\botp\\b|one.?time|\\bcvv\\b|verification code"
private let entryWords = "pass\\s?(?:word|code|phrase)|\\bpin\\b|\\botp\\b|one.?time|(?:verification|security|auth\\w*|sms|reset|confirm\\w*)\\s?code|\\bcvv\\b|\\bcvc\\b"

/// Whether the screen asks for a secret.
public func secretText(_ text: String) -> Bool { found(secretWords, in: text) }

/// Whether a field with these words takes a secret that is typed: a password, PIN or one-time code.
public func secretEntry(_ label: String) -> Bool { found(entryWords, in: label) }

/// A label of digits and marks only, such as a keypad key. It is never sent.
func keyLabel(_ label: String) -> Bool { label.contains(where: \.isNumber) && !label.contains(where: \.isLetter) }

public func sensitiveLabel(_ label: String) -> Bool { found(labelPattern, in: label) }

/// Whether a whole input must be covered: by what it is, what it is called, or what was typed into it.
public func hideField(value: String, label: String, secret: Bool = false) -> Bool {
    if secret || sensitiveLabel(label) || !sensitiveSpans(value).isEmpty { return true }
    let digits = value.replacingOccurrences(of: " ", with: "")
    return label.trimmingCharacters(in: .whitespaces).isEmpty && digits.count >= 3 && digits.allSatisfy(\.isNumber)
}
