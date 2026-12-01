import Foundation

/// What went wrong for the person. Matches the `kind` of the issue contract.
public enum IssueKind: String, Sendable {
    case signInFailed = "sign_in_failed"
    case signUpFailed = "sign_up_failed"
    case paymentFailed = "payment_failed"
    case transferFailed = "transfer_failed"
    case kycFailed = "kyc_failed"
    case otpFailed = "otp_failed"
    case requestFailed = "request_failed"
    case appError = "app_error"
    case custom = "custom"
}

public enum IssueError: Error, Equatable {
    case invalidCode(String)
    case blockedProperty(String)
    case tooManyProperties
}

private func matches(_ pattern: String, _ text: String) -> Bool {
    text.range(of: pattern, options: .regularExpression) != nil
}

private let blockedKey = "(^|_)(amount|amounts|fee|fees|rate|rates|price|prices|balance|balances|revenue|volume|usd|total|cost|salary|pin|pins|password|passwords|passcode|passcodes|pwd|secret|secrets|token|tokens|otp|cvv|cvc|csc|card|cards|ssn|bvn|nin|iban|account|accounts|routing|security|credential|credentials|mnemonic|seed|passport)($|_)"

/// Builds the body of `POST /v1/issues`. It has no place for a password: the message is masked,
/// property names that look like secrets or money are refused, and a malformed email or phone is left out.
public func buildIssue(
    installId: String, kind: IssueKind, at: Date, code: String? = nil, message: String? = nil, screen: String? = nil,
    httpStatus: Int? = nil, requestId: String? = nil, attemptedEmail: String? = nil, attemptedPhone: String? = nil,
    props: [String: Any] = [:]
) throws -> [String: Any] {
    if let code, !matches("^[a-z][a-z0-9_.]{0,63}$", code) { throw IssueError.invalidCode(code) }
    if props.count > 20 { throw IssueError.tooManyProperties }
    var cleaned: [String: Any] = [:]
    for (key, value) in props {
        guard matches("^[a-z][a-z0-9_]{0,39}$", key), !matches(blockedKey, key) else { throw IssueError.blockedProperty(key) }
        switch value {
        case let text as String: cleaned[key] = redactText(text, max: 200) ?? NSNull()
        case let flag as Bool: cleaned[key] = flag
        case let number as Int: cleaned[key] = number
        case let number as Double where number.isFinite: cleaned[key] = number
        case is NSNull: cleaned[key] = NSNull()
        default: continue
        }
    }
    var body: [String: Any] = [
        "issueId": "iss_" + Ids.random(24),
        "installId": installId,
        "kind": kind.rawValue,
        "at": ISO8601DateFormatter.engage.string(from: at),
    ]
    body["code"] = code
    body["message"] = message.flatMap { redactText($0, max: 300) }
    if let screen = screen?.trimmingCharacters(in: .whitespaces), !screen.isEmpty { body["screen"] = String(screen.prefix(128)) }
    if let httpStatus, (100...599).contains(httpStatus) { body["httpStatus"] = httpStatus }
    if let requestId, matches("^[A-Za-z0-9_.:-]{1,128}$", requestId) { body["requestId"] = requestId }
    if let email = attemptedEmail?.trimmingCharacters(in: .whitespaces).lowercased(), email.count <= 320, matches("^[^@\\s]{1,64}@[^@\\s]{1,255}$", email) {
        body["attemptedEmail"] = email
    }
    if let phone = attemptedPhone?.replacingOccurrences(of: "[\\s()-]", with: "", options: .regularExpression), matches("^\\+[1-9][0-9]{6,14}$", phone) {
        body["attemptedPhone"] = phone
    }
    if !cleaned.isEmpty { body["props"] = cleaned }
    return body
}
