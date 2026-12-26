package io.ftengage

import android.content.Context
import android.graphics.Typeface
import android.os.Build
import android.util.TypedValue
import android.widget.TextView
import org.json.JSONObject

/** How one block of words is set. Anything left out keeps your app's own look. */
data class InAppFont(
    /** `system`, `serif`, `mono`, or the name of a font your app already ships (a `res/font` name). */
    val family: String? = null,
    /** 100 to 900 in steps of 100. */
    val weight: Int? = null,
    /** Scaled points (sp), so the person's text size setting still applies. */
    val size: Int? = null,
    /** A multiple of the size. */
    val lineHeight: Float? = null,
    val letterSpacing: Float? = null,
    val italic: Boolean = false,
) {
    internal companion object {
        private val NAME = Regex("^[A-Za-z0-9 _-]{1,48}$")

        /** Reads a `font` object, keeping only the parts that are valid. */
        fun parse(raw: Any?): InAppFont? {
            val j = raw as? JSONObject ?: return null
            fun number(key: String, min: Double, max: Double) = (j.opt(key) as? Number)?.toDouble()?.takeIf { it in min..max }
            val font = InAppFont(
                (j.opt("family") as? String)?.takeIf { NAME.matches(it) },
                number("weight", 100.0, 900.0)?.let { it.toInt() / 100 * 100 },
                number("size", 10.0, 48.0)?.let { Math.round(it).toInt() },
                number("lineHeight", 0.9, 2.2)?.toFloat(),
                number("letterSpacing", -1.0, 6.0)?.toFloat(),
                j.opt("italic") == true,
            )
            return font.takeIf { it != InAppFont() }
        }
    }
}

private fun face(context: Context, name: String, held: Typeface?): Typeface? {
    if (Build.VERSION.SDK_INT >= 26) {
        val id = context.resources.getIdentifier(name.lowercase(java.util.Locale.ROOT).replace(' ', '_').replace('-', '_'), "font", context.packageName)
        if (id != 0) runCatching { return context.resources.getFont(id) }
    }
    val named = Typeface.create(name, Typeface.NORMAL)
    return if (named == Typeface.DEFAULT) held else named
}

/**
 * Sets [view] the way [font] asks. A size is in sp; [pixelsPerPoint] overrides that where a design limits how far text
 * grows. A font the app does not have keeps the one the view already uses.
 */
internal fun TextView.setInAppFont(font: InAppFont?, pixelsPerPoint: Float? = null) {
    if (font == null) return
    val held = typeface
    val family = when (font.family) {
        null -> held
        "system" -> Typeface.DEFAULT
        "serif" -> Typeface.SERIF
        "mono" -> Typeface.MONOSPACE
        else -> face(context, font.family, held)
    }
    val bold = font.weight?.let { it >= 600 } ?: (held?.isBold == true)
    if (font.weight != null && Build.VERSION.SDK_INT >= 28) {
        typeface = Typeface.create(family, font.weight, font.italic)
    } else {
        val style = if (bold && font.italic) Typeface.BOLD_ITALIC else if (bold) Typeface.BOLD else if (font.italic) Typeface.ITALIC else Typeface.NORMAL
        setTypeface(Typeface.create(family, Typeface.NORMAL), style)
    }
    font.size?.let {
        if (pixelsPerPoint != null) setTextSize(TypedValue.COMPLEX_UNIT_PX, it * pixelsPerPoint)
        else setTextSize(TypedValue.COMPLEX_UNIT_SP, it.toFloat())
    }
    font.lineHeight?.let {
        if (Build.VERSION.SDK_INT >= 28) lineHeight = Math.round(textSize * it) else setLineSpacing(0f, it / 1.17f)
    }
    font.letterSpacing?.let { letterSpacing = it * resources.displayMetrics.density / textSize }
}
