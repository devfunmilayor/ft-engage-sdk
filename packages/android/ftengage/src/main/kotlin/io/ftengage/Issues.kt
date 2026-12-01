package io.ftengage

import org.json.JSONObject
import java.util.Date

/** What went wrong for the person. Matches the `kind` of the issue contract. */
enum class IssueKind(val wire: String) {
    SIGN_IN_FAILED("sign_in_failed"),
    SIGN_UP_FAILED("sign_up_failed"),
    PAYMENT_FAILED("payment_failed"),
    TRANSFER_FAILED("transfer_failed"),
    KYC_FAILED("kyc_failed"),
    OTP_FAILED("otp_failed"),
    REQUEST_FAILED("request_failed"),
    APP_ERROR("app_error"),
    CUSTOM("custom"),
}

private val CODE = Regex("^[a-z][a-z0-9_.]{0,63}$")
private val REQUEST = Regex("^[A-Za-z0-9_.:-]{1,128}$")
private val EMAIL = Regex("^[^@\\s]{1,64}@[^@\\s]{1,255}$")
private val PHONE = Regex("^\\+[1-9][0-9]{6,14}$")
private val KEY = Regex("^[a-z][a-z0-9_]{0,39}$")
private val BLOCKED = Regex(
    "(^|_)(amount|amounts|fee|fees|rate|rates|price|prices|balance|balances|revenue|volume|usd|total|cost|salary|pin|pins|password|passwords|passcode|passcodes|pwd|secret|secrets|token|tokens|otp|cvv|cvc|csc|card|cards|ssn|bvn|nin|iban|account|accounts|routing|security|credential|credentials|mnemonic|seed|passport)($|_)",
)

/**
 * Builds the body of `POST /v1/issues`. It has no place for a password: the message is masked,
 * property names that look like secrets or money are refused, and a malformed email or phone is left out.
 */
fun buildIssue(
    installId: String,
    kind: IssueKind,
    at: Date,
    code: String? = null,
    message: String? = null,
    screen: String? = null,
    httpStatus: Int? = null,
    requestId: String? = null,
    attemptedEmail: String? = null,
    attemptedPhone: String? = null,
    props: Map<String, Any?> = emptyMap(),
): JSONObject {
    require(code == null || CODE.matches(code)) { "Issue code \"$code\" must be lowercase letters, digits, dots and underscores." }
    require(props.size <= 20) { "An issue can have at most 20 properties." }
    val cleaned = JSONObject()
    for ((key, value) in props) {
        require(KEY.matches(key) && !BLOCKED.containsMatchIn(key)) { "Property \"$key\" looks like a secret or money. FT.Engage does not accept it." }
        when (value) {
            is String -> cleaned.put(key, redactText(value, 200) ?: JSONObject.NULL)
            is Boolean, is Int, is Long -> cleaned.put(key, value)
            is Double -> if (value.isFinite()) cleaned.put(key, value)
            null -> cleaned.put(key, JSONObject.NULL)
        }
    }
    val body = JSONObject()
        .put("issueId", "iss_${Ids.random(24)}")
        .put("installId", installId)
        .put("kind", kind.wire)
        .put("at", isoNow(at))
    code?.let { body.put("code", it) }
    message?.let { redactText(it, 300) }?.let { body.put("message", it) }
    screen?.trim()?.takeIf { it.isNotEmpty() }?.let { body.put("screen", it.take(128)) }
    httpStatus?.takeIf { it in 100..599 }?.let { body.put("httpStatus", it) }
    requestId?.takeIf { REQUEST.matches(it) }?.let { body.put("requestId", it) }
    attemptedEmail?.trim()?.lowercase()?.takeIf { it.length <= 320 && EMAIL.matches(it) }?.let { body.put("attemptedEmail", it) }
    attemptedPhone?.replace(Regex("[\\s()-]"), "")?.takeIf { PHONE.matches(it) }?.let { body.put("attemptedPhone", it) }
    if (cleaned.length() > 0) body.put("props", cleaned)
    return body
}
