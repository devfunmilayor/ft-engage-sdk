package io.ftengage

import org.json.JSONObject
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** A share of the safe screen, held between limits in dp. */
data class SizeAxis(val pct: Int, val min: Int? = null, val max: Int? = null) {
    internal fun points(room: Int): Int {
        var v = floor(room * pct / 100.0 + 0.5).toInt()
        this.min?.let { v = kotlin.math.max(v, it) }
        this.max?.let { v = kotlin.math.min(v, it) }
        return v
    }
}

data class SizeBox(
    val width: SizeAxis? = null,
    val height: SizeAxis? = null,
    val radius: Int? = null,
    val padding: Int? = null,
    val position: String? = null,
    val fit: String? = null,
    val aspect: Double? = null,
) {
    internal val isEmpty get() = this == SizeBox()

    internal fun over(base: SizeBox) = SizeBox(
        width ?: base.width, height ?: base.height, radius ?: base.radius, padding ?: base.padding,
        position ?: base.position, fit ?: base.fit, aspect ?: base.aspect,
    )
}

data class FrameSize(
    val width: Int?,
    val height: Int?,
    val maxWidth: Int,
    val maxHeight: Int,
    val margin: Int,
    val radius: Int?,
    val padding: Int?,
    val position: String?,
    val fit: String?,
    val aspect: Double?,
)

/** How big the console asked for a message to be. Held to the same fixtures as the other SDKs. */
data class InAppSize(val phone: SizeBox = SizeBox(), val wide: SizeBox = SizeBox()) {
    fun resolve(
        layout: String, width: Double, height: Double, safeTop: Double = 0.0, safeBottom: Double = 0.0,
        safeLeft: Double = 0.0, safeRight: Double = 0.0, textScale: Double = 1.0,
    ): FrameSize? {
        val box = if (width >= WIDE_FROM) wide.over(phone) else phone
        if (box.isEmpty) return null
        val roomW = max(0.0, width - safeLeft - safeRight).toInt()
        val roomH = max(0.0, height - safeTop - safeBottom).toInt()
        val share = when (layout) { "banner" -> 0.5; "sheet" -> 0.92; else -> 1.0 }
        val capH = (roomH * share).toInt()
        val w = box.width?.let { min(roomW, max(it.points(roomW), min(200, roomW))) }
        val margin = when {
            layout == "sheet" || layout == "fullscreen" -> 0
            w != null -> min(16, (roomW - w) / 2)
            else -> 16
        }
        val h = box.height?.let {
            var v = it.points(roomH)
            if (layout != "image") v = floor(v * min(2.0, max(1.0, textScale)) + 0.5).toInt()
            val low = min(if (layout == "banner") 64 else 120, capH)
            minOf(capH, roomH - margin * 2, max(v, low))
        }
        return FrameSize(
            w, h, roomW, capH, margin, box.radius, box.padding?.let { min(it, (w ?: roomW) / 8) },
            if (layout == "sheet" || layout == "fullscreen") null else box.position, box.fit, box.aspect,
        )
    }

    companion object {
        const val WIDE_FROM = 600.0

        private fun number(v: Any?): Double? = (v as? Number)?.toDouble()?.takeIf { !it.isNaN() && !it.isInfinite() }

        private fun whole(v: Any?, low: Int, high: Int): Int? =
            number(v)?.let { min(high.toDouble(), max(low.toDouble(), floor(it + 0.5))).toInt() }

        private fun axis(j: JSONObject?, lowest: Int): SizeAxis? {
            val pct = whole(j?.opt("pct"), lowest, 100) ?: return null
            return SizeAxis(pct, whole(j?.opt("min"), 44, 1200), whole(j?.opt("max"), 44, 1600))
        }

        private fun box(j: JSONObject?): SizeBox = if (j == null) SizeBox() else SizeBox(
            axis(j.optJSONObject("width"), 20), axis(j.optJSONObject("height"), 10),
            whole(j.opt("radius"), 0, 48), whole(j.opt("padding"), 0, 48),
            (j.opt("position") as? String)?.takeIf { it in setOf("top", "center", "bottom") },
            (j.opt("fit") as? String)?.takeIf { it == "cover" || it == "contain" },
            number(j.opt("aspect"))?.let { min(4.0, max(0.5, it)) },
        )

        fun parse(j: JSONObject?): InAppSize? {
            if (j == null) return null
            val size = InAppSize(box(j.optJSONObject("phone")), box(j.optJSONObject("wide")))
            return size.takeUnless { it.phone.isEmpty && it.wide.isEmpty }
        }
    }
}
