package io.ftengage

import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

// The resolver of adaptive designs. The same rules run in every FT.Engage SDK and are checked against
// packages/contracts/fixtures/adapt/. Colours are `#RRGGBB`.

internal data class EngageScheme(
    val surface: String? = null,
    val onSurface: String? = null,
    val onSurfaceMuted: String? = null,
    val outline: String? = null,
    val primary: String? = null,
    val onPrimary: String? = null,
)

internal data class EngageShape(
    val card: Double? = null,
    val button: Double? = null,
    val buttonHeight: Double? = null,
    val font: String? = null,
    val headingFont: String? = null,
    val baseSize: Double? = null,
    val space: Double? = null,
)

/** Sizes are in density independent pixels. */
internal data class EngageLookEnv(
    val width: Double,
    val height: Double,
    val dark: Boolean = false,
    val highContrast: Boolean = false,
    val forcedColors: Boolean = false,
    val reducedMotion: Boolean = false,
    val rtl: Boolean = false,
    val textScale: Double = 1.0,
    val mappedLight: EngageScheme = EngageScheme(),
    val mappedDark: EngageScheme = EngageScheme(),
    val mapped: EngageShape = EngageShape(),
    val auto: EngageScheme = EngageScheme(),
    val autoShape: EngageShape = EngageShape(),
    val system: EngageScheme = EngageScheme(),
)

internal data class EngageColors(
    val surface: String,
    val onSurface: String,
    val muted: String,
    val outline: String,
    val primary: String,
    val onPrimary: String,
    val accentText: String,
)

internal data class EngageFrame(
    val window: String,
    val short: Boolean,
    val presentation: String,
    val width: Double,
    val place: String,
    val imageBeside: Boolean,
    val maxLines: Int?,
    val stackButtons: Boolean,
)

internal data class EngageRow(val blocks: List<Int>, val stacked: Boolean)
internal data class EngagePageLook(val rows: List<EngageRow>, val aligns: List<String?>)

internal data class EngageLook(
    val colors: EngageColors,
    val primaryOutline: Boolean,
    val cardRadius: Double,
    val buttonRadius: Double,
    val buttonHeight: Double,
    val font: String?,
    val headingFont: String?,
    val baseSize: Double,
    val space: Double,
    val frame: EngageFrame,
    val pages: List<EngagePageLook>,
    val motion: String,
    val rtl: Boolean,
    val textScale: Double,
    val dark: Boolean,
)

/** WCAG colour arithmetic with integer mixing, so every language gets the same colour. */
internal object EngageColorMath {
    private val HEX = Regex("^#[0-9A-Fa-f]{6}$")

    fun parse(raw: String?): String? = raw?.takeIf { HEX.matches(it) }?.uppercase()

    private fun channels(hex: String): IntArray {
        val n = hex.substring(1).toInt(16)
        return intArrayOf(n shr 16 and 255, n shr 8 and 255, n and 255)
    }

    fun hex(r: Int, g: Int, b: Int) = "#%02X%02X%02X".format(java.util.Locale.ROOT, r, g, b)

    private fun channel(v: Int): Double {
        val s = v / 255.0
        return if (s <= 0.04045) s / 12.92 else ((s + 0.055) / 1.055).pow(2.4)
    }

    private fun luminance(hex: String): Double {
        val c = channels(hex)
        return 0.2126 * channel(c[0]) + 0.7152 * channel(c[1]) + 0.0722 * channel(c[2])
    }

    fun contrast(a: String, b: String): Double {
        val x = luminance(a)
        val y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    fun mix(from: String, to: String, k: Int, steps: Int): String {
        val a = channels(from)
        val b = channels(to)
        val c = IntArray(3) { (a[it] * (steps - k) + b[it] * k + steps / 2) / steps }
        return hex(c[0], c[1], c[2])
    }

    fun ensure(fg: String, bg: String, min: Double): String {
        if (contrast(fg, bg) >= min) return fg.uppercase()
        val pole = if (contrast("#000000", bg) >= contrast("#FFFFFF", bg)) "#000000" else "#FFFFFF"
        for (k in 1..16) {
            val c = mix(fg, pole, k, 16)
            if (contrast(c, bg) >= min) return c
        }
        return pole
    }

    fun isDark(hex: String) = contrast(hex, "#000000") < contrast(hex, "#FFFFFF")
}

/** How an adaptive design is drawn here, or null for a design saved without `adapt: 1`: draw it as before. */
internal fun resolveLook(design: InAppDesign, env: EngageLookEnv): EngageLook? {
    if (design.adapt != 1) return null
    val (colors, primaryOutline) = resolveColors(design, env)
    val frame = resolveFrame(design, env)
    val mapped = env.mapped
    val auto = env.autoShape
    val family = mapped.font ?: auto.font
    return EngageLook(
        colors = colors,
        primaryOutline = primaryOutline,
        cardRadius = design.style.radius?.toDouble() ?: mapped.card ?: auto.card ?: 16.0,
        buttonRadius = mapped.button ?: auto.button ?: 10.0,
        buttonHeight = max(44.0, mapped.buttonHeight ?: auto.buttonHeight ?: 48.0),
        font = family,
        headingFont = mapped.headingFont ?: auto.headingFont ?: family,
        baseSize = mapped.baseSize ?: auto.baseSize ?: 14.0,
        space = mapped.space ?: auto.space ?: 8.0,
        frame = frame,
        pages = resolvePages(design, frame),
        motion = if (env.reducedMotion) "none" else design.style.animation ?: "pop",
        rtl = env.rtl,
        textScale = min(env.textScale, 2.0),
        dark = env.dark,
    )
}

private fun resolveColors(design: InAppDesign, env: EngageLookEnv): Pair<EngageColors, Boolean> {
    val dark = env.dark
    val forced = env.forcedColors
    val s = design.style
    val d = if (dark) s.dark else null
    val surfacePair = if (d?.background != null) d.background to d.text else s.backgroundHex to s.textHex
    val brandPair = if (d?.accent != null) d.accent to d.buttonText else s.accentHex to s.buttonTextHex
    fun ask(raw: String?) = if (forced) null else EngageColorMath.parse(raw)
    val askSurface = ask(surfacePair.first)
    val askText = ask(surfacePair.second)
    val askAccent = ask(brandPair.first)
    val askOnAccent = ask(brandPair.second)
    val layers = if (forced) listOf(env.system) else listOf(if (dark) env.mappedDark else env.mappedLight, env.auto)
    fun first(read: (EngageScheme) -> String?) = layers.firstNotNullOfOrNull { EngageColorMath.parse(read(it)) }

    val surface = askSurface ?: first { it.surface } ?: if (dark) "#16181D" else "#FFFFFF"
    var onSurface = askText ?: first { it.onSurface } ?: if (dark) "#F2F3F5" else "#14161C"
    val custom = askSurface != null || askText != null
    var muted = (if (custom) null else first { it.onSurfaceMuted }) ?: EngageColorMath.mix(surface, onSurface, 85, 100)
    val outline = (if (custom) null else first { it.outline }) ?: EngageColorMath.mix(surface, onSurface, if (EngageColorMath.isDark(surface)) 18 else 16, 100)
    val primary = askAccent ?: first { it.primary } ?: "#5B5BF6"
    var onPrimary = askOnAccent ?: first { it.onPrimary } ?: "#FFFFFF"

    val text = if (env.highContrast) 7.0 else 4.5
    val ui = if (env.highContrast) 4.5 else 3.0
    var accentText = primary
    if (!forced) {
        onSurface = EngageColorMath.ensure(onSurface, surface, text)
        muted = EngageColorMath.ensure(muted, surface, text)
        onPrimary = EngageColorMath.ensure(onPrimary, primary, text)
        accentText = EngageColorMath.ensure(primary, surface, text)
    }
    return EngageColors(surface, onSurface, muted, outline, primary, onPrimary, accentText) to (EngageColorMath.contrast(primary, surface) < ui)
}

private fun resolveFrame(design: InAppDesign, env: EngageLookEnv): EngageFrame {
    val window = if (env.width < 600) "compact" else if (env.width < 840) "medium" else "expanded"
    val short = env.height < 480
    val layout = design.layout
    fun fit(most: Double) = min(env.width - 32, most)
    val expanded = window == "expanded"

    var presentation = "dialog"
    var width = fit(if (window == "compact") 420.0 else if (window == "medium") 480.0 else 560.0)
    val position = design.position?.wire ?: if (layout == "banner") "top" else if (layout == "sheet") "bottom" else "center"
    var place = position
    when (layout) {
        "sheet" -> {
            presentation = if (expanded) "dialog" else "sheet"
            width = if (expanded) fit(560.0) else if (window == "compact") env.width else min(env.width, 560.0)
            place = if (expanded) "center" else "bottom"
        }
        "fullscreen" -> {
            presentation = if (expanded) "dialog" else "full"
            width = if (expanded) fit(720.0) else env.width
            place = "center"
        }
        "banner" -> {
            presentation = "banner"
            width = if (window == "compact") fit(Double.MAX_VALUE) else fit(if (window == "medium") 560.0 else 420.0)
            val bottom = !short && position == "bottom"
            place = if (expanded) (if (bottom) "bottomEnd" else "topEnd") else if (bottom) "bottom" else "top"
        }
    }
    return EngageFrame(
        window = window,
        short = short,
        presentation = presentation,
        width = width,
        place = place,
        imageBeside = short && layout in listOf("modal", "carousel", "fullscreen"),
        maxLines = if (short && layout == "banner") 2 else null,
        stackButtons = env.textScale >= 1.3,
    )
}

private fun resolvePages(design: InAppDesign, frame: EngageFrame): List<EngagePageLook> = design.pages.mapIndexed { p, blocks ->
    val layouts = blocks.indices.map { design.blockLayout(p, it) }
    val groups = ArrayList<MutableList<Int>>()
    for (i in blocks.indices) {
        val row = layouts[i].row
        val last = groups.lastOrNull()
        if (row != null && last != null && layouts[i - 1].row == row && last.size < 3) last.add(i) else groups.add(mutableListOf(i))
    }
    EngagePageLook(
        groups.map { g -> EngageRow(g, g.size > 1 && frame.stackButtons && (frame.window == "compact" || g.any { blocks[it] is DesignBlock.Button })) },
        layouts.map { it.align },
    )
}
