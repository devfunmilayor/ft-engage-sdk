package io.ftengage

/**
 * What counts as sensitive on a recorded screen. Everything else is shown as it was: passwords, PINs, one-time codes,
 * card, account and identity numbers (BVN, NIN, SSN, SIN, passport), email addresses and phone numbers.
 */
private val EMAIL = Regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
private val RUN = Regex("\\+?\\(?\\d(?:(?:[\\d ()\\-/.]|,(?=\\d{3}))*\\d)?")
private val BETWEEN = Regex("\\s+(?:[-–]\\s+)?")
private val CLOCK = Regex("\\d{1,2}")
private val DATE = Regex("\\d{4}[-/.]\\d{1,2}[-/.]\\d{1,2}|\\d{1,2}[-/.]\\d{1,2}[-/.]\\d{2,4}")
private val MONEY = Regex("(?:[₦\$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\b)\\s?$", RegexOption.IGNORE_CASE)
private val AMOUNT = Regex("\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?|\\d+\\.\\d{1,2}")
private val SSN = Regex("\\d{3}[- ]\\d{2}[- ]\\d{4}")
private val LABEL = Regex(
    "pass[\\s_-]?(?:word|code|phrase)|\\bpin\\b|\\botp\\b|one.?time|(?:verification|security|auth\\w*|sms|reset|confirm\\w*)\\s?code|\\bcode sent|" +
        "\\bcvv\\b|\\bcvc\\b|card[\\s_-]?(?:number|no\\b)|expiry|expiration|account[\\s_-]?(?:number|no\\b)|\\biban\\b|routing|sort code|" +
        "\\bbvn\\b|\\bnin\\b|\\bssn\\b|social\\s(?:security|insurance)|\\bsin\\b|national\\s?(?:id|identity|insurance)|" +
        "identi(?:ty|fication)\\s?(?:number|no\\b)|\\bid\\s?(?:number|no\\b)|passport|licen[cs]e\\s?(?:number|no\\b)|\\btax\\s?id|\\btin\\b|" +
        "voter|date of birth|\\bdob\\b|secret|e-?mail|phone|\\btel\\b|mobile\\s?(?:number|no\\b)",
    RegexOption.IGNORE_CASE,
)

private val SECRET_WORDS = Regex("\\bpin\\b|passcode|password|\\botp\\b|one.?time|\\bcvv\\b|verification code", RegexOption.IGNORE_CASE)
private val ENTRY = Regex(
    "pass\\s?(?:word|code|phrase)|\\bpin\\b|\\botp\\b|one.?time|(?:verification|security|auth\\w*|sms|reset|confirm\\w*)\\s?code|\\bcvv\\b|\\bcvc\\b",
    RegexOption.IGNORE_CASE,
)

/** Whether the screen asks for a secret. */
fun secretText(text: String): Boolean = SECRET_WORDS.containsMatchIn(text)

/** Whether a field with these words takes a secret that is typed: a password, PIN or one-time code. */
fun secretEntry(label: String): Boolean = ENTRY.containsMatchIn(label)

/** A label of digits and marks only, such as a keypad key. It is never sent. */
fun keyLabel(label: String): Boolean = label.any { it.isDigit() } && label.none { it.isLetter() }

/** A run that is only dates, the hour after a date, and grouped amounts. */
private fun harmless(run: String): Boolean {
    val parts = run.split(BETWEEN)
    return parts.size > 1 && parts.indices.all { i ->
        DATE.matches(parts[i]) || AMOUNT.matches(parts[i]) || (i > 0 && DATE.matches(parts[i - 1]) && CLOCK.matches(parts[i]))
    }
}

fun sensitiveSpans(text: String): List<IntRange> {
    val spans = EMAIL.findAll(text).map { it.range }.toMutableList()
    for (m in RUN.findAll(text)) {
        val run = m.value
        if (!SSN.matches(run)) {
            if (run.count { it.isDigit() } < 6 || DATE.matches(run) || AMOUNT.matches(run)) continue
            if (harmless(run) || MONEY.containsMatchIn(text.substring(0, m.range.first))) continue
        }
        spans += m.range
    }
    return spans
}

fun sensitiveLabel(label: String): Boolean = LABEL.containsMatchIn(label)

/** Whether a whole input must be covered: by what it is, what it is called, or what was typed into it. */
fun hideField(value: String, label: String, secret: Boolean = false): Boolean {
    if (secret || sensitiveLabel(label)) return true
    if (sensitiveSpans(value).isNotEmpty()) return true
    val digits = value.replace(" ", "")
    return label.isBlank() && digits.length >= 3 && digits.all { it.isDigit() }
}
