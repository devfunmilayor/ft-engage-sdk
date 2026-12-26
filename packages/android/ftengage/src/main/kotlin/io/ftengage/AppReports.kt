package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/** What this SDK draws, told to the server with the in-app feed: adaptive designs (1) and slots (2). */
internal const val IN_APP_RENDERER = 2

internal val delayed = Executors.newSingleThreadScheduledExecutor { r -> Thread(r, "ft-engage-reports").apply { isDaemon = true } }

/**
 * The brand-level colours, type and shape of one app, sent so the console can preview messages in them. It has no
 * field for anything about the person, their settings, their screen's size or what is on it.
 *
 * Colours are by role (`primary`, `onPrimary`, `surface`, `onSurface`, `onSurfaceMuted`, `outline`, `error`) as
 * `#RRGGBB`; [sources] says where each value came from: `auto`, `mapped` or `default`.
 */
data class EngageAppLook(
    val light: Map<String, String>? = null,
    val dark: Map<String, String>? = null,
    val family: String? = null,
    val headingFamily: String? = null,
    val baseSize: Double? = null,
    val card: Double? = null,
    val button: Double? = null,
    val buttonHeight: Double? = null,
    val sources: Map<String, String> = emptyMap(),
) {
    /** The look part of the body of `POST /v1/app-look`, or null with no colour to report. */
    internal fun body(light: Map<String, String>?, dark: Map<String, String>?): JSONObject? {
        if (light.isNullOrEmpty() && dark.isNullOrEmpty()) return null
        fun clamp(v: Double, lo: Double, hi: Double) = ((v * 10).roundToInt() / 10.0).coerceIn(lo, hi)
        fun name(s: String?) = s?.takeIf { Regex("^[A-Za-z0-9 _-]{1,64}$").matches(it) }
        val body = JSONObject().put("v", 1).put("schemes", JSONObject().put("light", light?.let { JSONObject(it) } ?: JSONObject.NULL).put("dark", dark?.let { JSONObject(it) } ?: JSONObject.NULL))
        val type = JSONObject()
        name(family)?.let { type.put("family", it) }
        name(headingFamily)?.let { type.put("headingFamily", it) }
        baseSize?.let { type.put("baseSize", clamp(it, 8.0, 32.0)) }
        val shape = JSONObject()
        card?.let { shape.put("card", clamp(it, 0.0, 64.0)) }
        button?.let { shape.put("button", clamp(it, 0.0, 64.0)) }
        if (type.length() > 0) body.put("type", type)
        if (shape.length() > 0) body.put("shape", shape)
        buttonHeight?.let { body.put("button", JSONObject().put("height", clamp(it, 24.0, 96.0))) }
        if (sources.isNotEmpty()) body.put("sources", JSONObject(sources))
        return body
    }
}

/** The same object always written the same way, to tell whether it changed. */
internal fun canonical(value: Any?): String = when (value) {
    is JSONObject -> value.keys().asSequence().toList().sorted().joinToString(",", "{", "}") { "$it:${canonical(value.get(it))}" }
    is JSONArray -> (0 until value.length()).joinToString(",", "[", "]") { canonical(value.get(it)) }
    else -> value.toString()
}

/** One slot as it is reported. */
internal data class SlotSeen(val id: String, val screen: String?, val width: Int?, val height: Int?) {
    fun json(): JSONObject = JSONObject().put("id", id).apply {
        screen?.let { put("screen", it) }
        width?.let { put("width", it) }
        height?.let { put("height", it) }
    }

    companion object {
        fun load(raw: String?): List<SlotSeen> {
            val a = raw?.let { runCatching { JSONArray(it) }.getOrNull() } ?: return emptyList()
            return (0 until a.length()).mapNotNull { i ->
                val j = a.optJSONObject(i) ?: return@mapNotNull null
                val id = (j.opt("id") as? String)?.takeIf(::isSlotId) ?: return@mapNotNull null
                SlotSeen(id, j.opt("screen") as? String, j.opt("width") as? Int, j.opt("height") as? Int)
            }
        }

        fun save(list: List<SlotSeen>): String = JSONArray(list.map { it.json() }).toString()
    }
}
