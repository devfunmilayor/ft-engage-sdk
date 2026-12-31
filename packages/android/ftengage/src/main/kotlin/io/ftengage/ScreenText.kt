package io.ftengage

private val word = Regex("\\p{L}[\\p{L}\\p{M}'’]*")
private val cased = Regex("[\\p{Lu}\\p{Lt}\\p{Lo}]")
private val initial = Regex("^[A-Z]$")
private val ending = Regex("'(s|re|ve|ll|d|t|m)$")
private val street = Regex(
    "\\b\\d+[a-z]?\\b[,./-]?\\s*(?:[\\p{L}\\p{M}'’.-]+[\\s,]+){0,4}?(?:street|str|st|road|rd|avenue|ave|crescent|boulevard|blvd|expressway|highway)\\b",
    RegexOption.IGNORE_CASE,
)
private val namedPlace = Regex(
    "\\b\\d+[A-Za-z]?\\b[,./-]?\\s*(?:\\p{Lu}[\\p{L}\\p{M}'’.-]*[\\s,]+){1,4}(?:Close|CLOSE|Lane|LANE|Drive|DRIVE|Way|WAY|Court|COURT|Estate|ESTATE|Layout|LAYOUT|Place|PLACE|Terrace|TERRACE)\\b",
)
private val unit = Regex(
    "\\b(?:p\\.?\\s?o\\.?\\s?box|pmb)\\s*\\d|\\b(?:plot|flat|block|house|apartment|apt|suite)\\s*\\d+[a-z]?\\b[,\\s]+\\p{L}",
    RegexOption.IGNORE_CASE,
)

/** Whether screen text reads like a street or postal address. */
fun looksLikeAddress(value: String): Boolean {
    val text = value.replace(Regex("\\s+"), " ")
    return street.containsMatchIn(text) || namedPlace.containsMatchIn(text) || unit.containsMatchIn(text)
}

private fun cover(text: String, dated: Boolean) = word.replace(text) { m ->
    val found = m.value
    if (!cased.containsMatchIn(found) || initial.matches(found)) return@replace found
    val base = found.lowercase(java.util.Locale.ROOT).replace('’', '\'').replace(ending, "")
    if (base in screenWords || (dated && base in screenMonths)) found else "•".repeat(found.codePointCount(0, found.length))
}

/**
 * Text read off a screen, ready to leave the device. An address is dropped whole. Any capitalised word that is not a
 * common interface word is covered, so a person's name on its own never leaves. Then the usual masking applies.
 */
fun screenText(value: String, max: Int = 120, names: (String) -> String = ::hideNames): String? {
    if (looksLikeAddress(value)) return "•••"
    return redactText(names(value), max)?.let { cover(it, value.any(Char::isDigit)) }
}

/** [value] as it may be sent: [screenText] when [strict], otherwise names, emails, money and long numbers masked. */
fun shownText(value: String, strict: Boolean, max: Int = 120, names: (String) -> String = ::hideNames): String? =
    if (strict) screenText(value, max, names) else redactText(names(value), max)
