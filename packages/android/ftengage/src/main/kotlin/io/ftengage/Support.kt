package io.ftengage

import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder
import java.security.SecureRandom

private val email = Regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
private val money = Regex("(?:[₦$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR)\\b)\\s?\\d[\\d,.]*(?:\\s\\d[\\d,.]*)*", RegexOption.IGNORE_CASE)
private val moneyDigits = Regex("\\d[\\d,.\\s]*")
private val digits = Regex("\\d(?:[\\d\\s,.\\-/]*\\d)?")

/** Masks emails, amounts of money and runs of four or more digits, the same way on every platform. */
fun redactText(value: String, max: Int = 120): String? {
    val trimmed = value.trim().replace(Regex("\\s+"), " ")
    if (trimmed.isEmpty()) return null
    val masked = trimmed
        .replace(email, "•••@•••")
        .replace(money) { m -> m.value.replaceFirst(moneyDigits, "•••") }
        .replace(digits) { m -> if (m.value.count { it.isDigit() } >= 4) m.value.map { if (it.isDigit()) '•' else it }.joinToString("") else m.value }
    val points = masked.codePoints().toArray()
    return if (points.size <= max) masked else String(points, 0, max)
}

internal object Ids {
    private const val ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyz"
    private val random = SecureRandom()
    fun random(n: Int) = (1..n).map { ALPHABET[random.nextInt(36)] }.joinToString("")
    fun install() = "inst_${random(24)}"
    fun event() = "evt_${random(24)}"
    fun session() = "s${random(8)}"
    fun fnv(text: String): String {
        var hash = 0x811c9dc5L
        for (c in text) {
            hash = hash xor c.code.toLong()
            hash = (hash * 0x01000193L) and 0xffffffffL
        }
        return hash.toString(16).padStart(8, '0')
    }
}

/** The last few things the person did, attached to errors. */
class Trail(private val size: Int = 12) {
    private val steps = ArrayDeque<String>()

    @Synchronized fun add(step: String) {
        val clean = redactText(step, 60) ?: return
        if (steps.lastOrNull() == clean) return
        steps.addLast(clean)
        if (steps.size > size) steps.removeFirst()
    }

    @Synchronized fun describe(): String? {
        var out = ""
        for (step in steps.reversed()) {
            val next = if (out.isEmpty()) step else "$step > $out"
            if (next.length > 256) break
            out = next
        }
        return out.ifEmpty { null }
    }

    @Synchronized fun clear() = steps.clear()
}

data class LinkSource(val host: String?, val source: String?, val medium: String?, val campaign: String?, val clickIdType: String?, val referrer: String?)

val CLICK_IDS = listOf("fbclid" to "meta", "ttclid" to "tiktok", "ScCid" to "snapchat", "sccid" to "snapchat", "gclid" to "google", "gbraid" to "google", "wbraid" to "google", "twclid" to "x", "li_fat_id" to "linkedin")

/** Reads where a person came from out of the link that opened the app. */
fun readLink(link: String): LinkSource? {
    val uri = try { URI(link) } catch (_: Exception) { return null }
    val params = (uri.rawQuery ?: "").split("&").mapNotNull {
        val i = it.indexOf('=')
        if (i <= 0) null else it.substring(0, i) to URLDecoder.decode(it.substring(i + 1), "UTF-8")
    }.toMap()
    fun value(k: String) = params[k]?.takeIf { it.isNotEmpty() }
    fun clean(v: String?) = v?.takeIf { Regex("^[A-Za-z0-9_.-]{1,64}$").matches(it) }
    val kept = mutableListOf<Pair<String, String>>()
    for (k in listOf("utm_source", "utm_medium", "utm_campaign", "utm_content", "utm_term")) value(k)?.let { kept += k to it.take(100) }
    var type: String? = null
    for ((k, network) in CLICK_IDS) if (type == null) value(k)?.let { type = network; kept += k to it.take(500) }
    val source = clean(value("utm_source")) ?: type
    if (source == null && type == null) return null
    val referrer = kept.joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }.take(1000)
    return LinkSource(uri.host, source, clean(value("utm_medium")) ?: type?.let { "paid" }, clean(value("utm_campaign")), type, referrer.ifEmpty { null })
}

private fun messageParts(text: String): List<String> {
    val parts = mutableListOf<String>()
    var rest = text
    while (rest.length > 256 && parts.size < 2) {
        val space = rest.lastIndexOf(' ', 256)
        val cut = if (space > 0) space else 256
        parts += rest.substring(0, cut)
        rest = rest.substring(cut).trimStart()
    }
    parts += rest.take(256)
    return parts
}

/** An uncaught error turned into `app.error` properties. */
fun errorProps(error: Throwable, fatal: Boolean, trail: String?, source: String, appPackage: String? = null): Map<String, Any> {
    val type = error.javaClass.simpleName.ifEmpty { "Throwable" }.take(120)
    val full = redactText(hideNames(error.message ?: type), 768) ?: type
    val message = full.take(200)
    val skip = listOf("java.", "javax.", "kotlin.", "kotlinx.", "android.", "androidx.", "com.android.", "dalvik.", "io.ftengage.", "sun.", "jdk.", "org.junit.")
    val frames = error.stackTrace.asSequence()
        .filter { f -> skip.none { f.className.startsWith(it) } && (appPackage == null || f.className.startsWith(appPackage)) }
        .take(5)
        .map { "${it.className.substringAfterLast('.')}.${it.methodName} (${it.fileName}:${it.lineNumber})" }
        .toList()
    val joined = frames.joinToString(" < ").take(256)
    return buildMap {
        put("type", type)
        messageParts(full).forEachIndexed { i, part -> put(if (i == 0) "message" else "message_${i + 1}", part) }
        put("signature", Ids.fnv("$type@${frames.firstOrNull() ?: message}"))
        put("fatal", fatal)
        put("source", source)
        if (joined.isNotEmpty()) put("frames", joined)
        trail?.let { put("trail", it) }
    }
}
