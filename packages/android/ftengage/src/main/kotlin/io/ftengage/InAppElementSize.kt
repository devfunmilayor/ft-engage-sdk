package io.ftengage

import org.json.JSONObject
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** The size asked for one block: width in dp or as a share of its room, height in dp, and the space above it. */
data class ElementBox(
    val width: Int? = null,
    val widthPct: Int? = null,
    val height: Int? = null,
    val fit: String? = null,
    val gap: Int? = null,
) {
    internal val isEmpty get() = this == ElementBox()

    internal fun over(base: ElementBox): ElementBox {
        val own = width != null || widthPct != null
        return ElementBox(if (own) width else base.width, if (own) widthPct else base.widthPct, height ?: base.height, fit ?: base.fit, gap ?: base.gap)
    }
}

data class ElementSize(val width: Int?, val height: Int?, val fit: String?, val gap: Int?)

/** One block's sizes for phones and wide windows. Held to the same fixtures as the other SDKs. */
data class InAppBlockBox(val phone: ElementBox = ElementBox(), val wide: ElementBox = ElementBox()) {
    fun boxFor(windowWidth: Double) = if (windowWidth >= InAppSize.WIDE_FROM) wide.over(phone) else phone

    /** Never wider than [room]; a picture narrowed by it keeps its shape; words grow with the text size, up to twice. */
    fun resolve(type: String, windowWidth: Double, room: Double, textScale: Double = 1.0): ElementSize? {
        val own = boxFor(windowWidth)
        if (own.isEmpty) return null
        val space = max(0, floor(room).toInt())
        val asked = own.width ?: own.widthPct?.let { floor(space * it / 100.0 + 0.5).toInt() }
        val width = asked?.let { max(min(it, space), min(24, space)) }
        var height = own.height
        if (height != null) {
            if (type == "image" && asked != null && width!! < asked) height = max(1, floor(height * width.toDouble() / asked + 0.5).toInt())
            if (type in WORDS) height = floor(height * min(2.0, max(1.0, textScale)) + 0.5).toInt()
        }
        return ElementSize(width, height, own.fit, own.gap)
    }

    companion object {
        private val WORDS = setOf("heading", "text", "button", "rating", "countdown", "code")

        private fun whole(j: JSONObject, key: String, low: Int, high: Int): Int? =
            (j.opt(key) as? Number)?.toDouble()?.takeIf { !it.isNaN() && !it.isInfinite() }
                ?.let { min(high.toDouble(), max(low.toDouble(), floor(it + 0.5))).toInt() }

        private fun box(j: JSONObject?): ElementBox {
            if (j == null) return ElementBox()
            val width = whole(j, "width", 24, 1600)
            return ElementBox(
                width, if (width == null) whole(j, "widthPct", 5, 100) else null, whole(j, "height", 1, 1200),
                (j.opt("fit") as? String)?.takeIf { it == "cover" || it == "contain" }, whole(j, "gap", 0, 64),
            )
        }

        fun parse(j: JSONObject?): InAppBlockBox? {
            if (j == null) return null
            val parsed = InAppBlockBox(box(j.optJSONObject("phone")), box(j.optJSONObject("wide")))
            return parsed.takeUnless { it.phone.isEmpty && it.wide.isEmpty }
        }
    }
}
