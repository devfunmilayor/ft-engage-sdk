package io.ftengage

import org.json.JSONArray
import org.json.JSONObject

private val FAILED = setOf("payment.failed", "payment_failed", "checkout.payment_failed")
private val PAID = setOf("payment.succeeded", "payment.completed", "payment_succeeded", "checkout.completed")
private const val DAY_MS = 24 * 3_600_000L
private const val KEY = "inapp.calm"

/**
 * Keeps to the console's attention limits on the device, also offline: the daily pop-up limit, screens where
 * nothing shows, and promotions held after a failed payment. Its owner guards it against threads.
 */
internal class InAppCalm(private val storage: EngageStorage, private val now: () -> Long) {
    private var cap: Int? = null
    private var holdMs: Long? = null
    private var marked: Set<String> = emptySet()
    private var popups: List<Long> = emptyList()
    private var failedAt: Long? = null
    var appScreens: Set<String> = emptySet()
    var screen: String? = null

    init {
        read(storage.get("inapp.messages"))
        runCatching { JSONObject(storage.get(KEY) ?: "{}") }.getOrNull()?.let { j ->
            j.optJSONArray("popups")?.let { a -> popups = (0 until a.length()).map { a.optLong(it) } }
            failedAt = j.optLong("failedAt").takeIf { it > 0 }
        }
    }

    val sensitive: Boolean get() = screen?.let { it in marked || it in appScreens } == true

    private val held: Boolean get() {
        val hold = holdMs ?: return false
        val at = failedAt ?: return false
        return now() - at < hold
    }

    fun allowsPopup(essential: Boolean): Boolean {
        if (sensitive) return false
        if (essential) return true
        val since = now() - DAY_MS
        return !held && cap?.let { limit -> popups.count { it > since } < limit } != false
    }

    fun allowsSlot(essential: Boolean): Boolean = !sensitive && (essential || !held)

    /** The rules that came with the feed. A feed without them lifts them. */
    fun read(feed: String?) {
        val rules = runCatching { JSONObject(feed!!).optJSONObject("calm") }.getOrNull()
        cap = (rules?.opt("popupDailyCap") as? Int)?.takeIf { it > 0 }
        holdMs = (rules?.opt("paymentHoldHours") as? Int)?.takeIf { it > 0 }?.let { it * 3_600_000L }
        marked = rules?.optJSONArray("sensitiveScreens")?.let { a -> (0 until a.length()).mapNotNull { a.opt(it) as? String }.toSet() } ?: emptySet()
    }

    /** True when [event] started or ended a hold. */
    fun note(event: String): Boolean {
        if (event in FAILED) {
            paymentFailed()
            return true
        }
        if (event !in PAID || failedAt == null) return false
        failedAt = null
        save()
        return true
    }

    fun paymentFailed() {
        failedAt = now()
        save()
    }

    fun popupShown() {
        val t = now()
        popups = popups.filter { it > t - DAY_MS } + t
        save()
    }

    fun forget() {
        read(null)
        popups = emptyList()
        failedAt = null
        storage.set(KEY, null)
    }

    private fun save() {
        val j = JSONObject().put("popups", JSONArray(popups))
        failedAt?.let { j.put("failedAt", it) }
        storage.set(KEY, j.toString())
    }
}
