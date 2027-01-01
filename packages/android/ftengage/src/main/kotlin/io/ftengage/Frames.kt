package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom
import java.util.Date

/** What is painted over in a real-screen frame before it leaves the device. */
enum class PrivacyLevel(val wire: String) {
    /** The screen as it was, with only sensitive values covered: passwords, PINs, codes and identity, card and account numbers. */
    SENSITIVE("sensitive"),
    /** Text inputs, password fields, anything marked sensitive, web views, video and visible text holding personal data. */
    INPUTS("inputs"),
    /** Everything above and all text. */
    TEXT("text"),
    /** Everything above and all images. */
    STRUCTURE("structure"),
}

/** Why a frame was taken. */
enum class FrameReason(val wire: String) { SCREEN("screen"), ERROR("error"), BEFORE_ERROR("before_error"), CHANGE("change") }

const val MASKING_VERSION = 3

/** How real-screen frames are taken and sent. Replay is off until you set `EngageConfig.frames`. */
data class FrameConfig(
    val level: PrivacyLevel = PrivacyLevel.SENSITIVE,
    val width: Int = 360,
    val maxPerVisit: Int = 120,
    val minGapMs: Long = 500,
    val dailyBytes: Int = 30 * 1024 * 1024,
    val everythingOnMobileData: Boolean = true,
    val maskBudgetMs: Long = 500,
)

/** A masked frame ready to send. */
class CapturedFrame(
    val bytes: ByteArray, val mime: String, val width: Int, val height: Int, val hash: String,
    /** Where placeholders were drawn, for replay to animate over them. */
    val masks: List<MaskShape> = emptyList(),
)

/** What reading a screen found. */
sealed class ContentChange {
    object None : ContentChange()
    object Changed : ContentChange()
    data class Error(val message: String) : ContentChange()
}

/** A 64-bit average hash of 64 grey values, as 16 hex characters. */
fun averageHash(grey: IntArray): String {
    require(grey.size == 64)
    val mean = grey.sum() / 64.0
    var bits = 0UL
    for (v in grey) bits = (bits shl 1) or (if (v >= mean) 1UL else 0UL)
    return bits.toString(16).padStart(16, '0')
}

fun hashDistance(a: String, b: String): Int =
    runCatching { java.lang.Long.bitCount(a.toULong(16).toLong() xor b.toULong(16).toLong()) }.getOrDefault(64)

internal fun base64(bytes: ByteArray): String =
    try {
        java.util.Base64.getEncoder().encodeToString(bytes)
    } catch (e: NoClassDefFoundError) {
        android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
    }

private val random = SecureRandom()
private fun hex(bytes: Int) = ByteArray(bytes).also(random::nextBytes).joinToString("") { "%02x".format(it) }
internal fun newFrameId() = "f${hex(8)}"
internal fun newReplaySid() = "s${hex(4)}"

/**
 * Sends frames within the data rules: error frames at once, the rest only on Wi-Fi unless allowed, never more than
 * the daily budget, and nothing at all once the server says replay is off. Blocking; call off the main thread.
 */
internal class FrameUploader(
    private val storage: EngageStorage,
    private val now: () -> Long,
    private val config: FrameConfig,
    private val unmetered: () -> Boolean,
    private val post: (String) -> Int?,
) {
    private val waiting = ArrayList<Pair<String, JSONObject>>()
    private val sent = HashSet<String>()
    var disabled = false
        private set

    val waitingCount: Int @Synchronized get() = waiting.size

    @Synchronized fun add(id: String, body: JSONObject, urgent: Boolean) {
        if (disabled) return
        if (urgent) {
            send(id, body)
            return
        }
        waiting += id to body
        while (waiting.size > 30) waiting.removeAt(0)
        pump()
    }

    @Synchronized fun sendNow(id: String) {
        val i = waiting.indexOfFirst { it.first == id }
        if (i < 0) return
        val item = waiting.removeAt(i)
        send(item.first, item.second)
    }

    @Synchronized fun pump() {
        if (disabled || waiting.isEmpty() || !(config.everythingOnMobileData || unmetered())) return
        while (waiting.isNotEmpty()) {
            val (id, body) = waiting.first()
            if (!send(id, body)) return
            if (waiting.isNotEmpty()) waiting.removeAt(0)
        }
    }

    @Synchronized fun clear() = waiting.clear()

    private fun send(id: String, body: JSONObject): Boolean {
        if (id in sent) return true
        val size = body.optString("data").length * 3 / 4
        val day = isoNow(Date(now())).take(10)
        val saved = storage.get("frames.budget")
        val used = if (saved != null && saved.startsWith("$day:")) saved.drop(11).toIntOrNull() ?: 0 else 0
        if (used + size > config.dailyBytes) return true
        val status = post(body.toString())
        if (status == 403) {
            disabled = true
            waiting.clear()
            return false
        }
        if (status == null || status >= 500 || status == 429) return false
        storage.set("frames.budget", "$day:${used + size}")
        sent += id
        return true
    }
}

/** Collects replay events into chunks for `POST /v1/replay`. */
internal class ReplayChunks {
    var sid = newReplaySid()
        private set
    private var started: Long? = null
    private var seq = 0
    private val events = ArrayList<JSONObject>()
    private var total = 0

    @Synchronized fun add(event: JSONObject, at: Long): Boolean {
        val start = started ?: at.also { started = it }
        val t = at - start
        if (t < 0 || t > 86_400_000 || total >= 5000) return false
        events += event.put("t", t)
        total += 1
        return true
    }

    /** Flags the latest tap still waiting to be sent as the one that completed a rage burst. */
    @Synchronized fun markRage() {
        events.lastOrNull { it.optString("k") == "tap" }?.put("rage", true)
    }

    @Synchronized fun take(installId: String, platform: String): JSONObject? {
        val start = started ?: return null
        if (events.isEmpty()) return null
        val batch = events.take(100)
        repeat(batch.size) { events.removeAt(0) }
        val chunk = JSONObject().put("installId", installId).put("sid", sid).put("seq", seq).put("startedAt", isoNow(Date(start)))
            .put("platform", platform).put("events", JSONArray(batch))
        seq += 1
        return chunk
    }

    @Synchronized fun restart() {
        sid = newReplaySid()
        started = null
        seq = 0
        events.clear()
        total = 0
    }
}
