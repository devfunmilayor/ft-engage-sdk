package io.ftengage

import android.app.Activity
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.provider.Settings
import android.util.TypedValue
import android.view.View

/** Colours for one mode, when light and dark differ. */
data class EngageDesignColors(
    val primary: Int? = null,
    val onPrimary: Int? = null,
    val surface: Int? = null,
    val onSurface: Int? = null,
    val muted: Int? = null,
    val outline: Int? = null,
)

/**
 * What to tell messages that match your app, for what cannot be read from the activity's theme (a Compose theme cannot).
 * Everything is optional. Colours are ARGB ints (`Color.rgb(…)`, `getColor(R.color.brand)`), sizes are dp, [baseSize]
 * is sp, and [font] and [headingFont] are the name of a font in `res/font` or of a system family.
 */
data class EngageDesign(
    val primary: Int? = null,
    val onPrimary: Int? = null,
    val surface: Int? = null,
    val onSurface: Int? = null,
    val muted: Int? = null,
    val outline: Int? = null,
    val light: EngageDesignColors? = null,
    val dark: EngageDesignColors? = null,
    val radius: Float? = null,
    val buttonRadius: Float? = null,
    val buttonHeight: Float? = null,
    val font: String? = null,
    val headingFont: String? = null,
    val baseSize: Float? = null,
    val space: Float? = null,
)

/** Reads the app's look from an activity and what the developer declared. */
internal object EngageTheme {
    /** What the activity's theme says, for the mode it is in. */
    class Auto(val colors: EngageScheme, val shape: EngageShape, val dark: Boolean, val error: String?)

    private fun rgb(c: Int) = EngageColorMath.hex(Color.red(c), Color.green(c), Color.blue(c))

    /** [c] as it looks over [under]. */
    private fun solid(c: Int?, under: Int?): Int? {
        if (c == null) return null
        val a = Color.alpha(c)
        if (a == 255 || under == null) return c or (0xFF shl 24)
        fun part(top: Int, bottom: Int) = (top * a + bottom * (255 - a) + 127) / 255
        return Color.rgb(part(Color.red(c), Color.red(under)), part(Color.green(c), Color.green(under)), part(Color.blue(c), Color.blue(under)))
    }

    /** An attribute of the app's own theme libraries (AppCompat, Material), looked up by name so none is required. */
    private fun appAttr(activity: Activity, name: String): Int = activity.resources.getIdentifier(name, "attr", activity.packageName)

    private fun color(activity: Activity, attr: Int): Int? {
        if (attr == 0) return null
        return runCatching {
            val a = activity.theme.obtainStyledAttributes(intArrayOf(attr))
            try { a.getColorStateList(0)?.defaultColor } finally { a.recycle() }
        }.getOrNull()
    }

    fun auto(activity: Activity): Auto {
        fun app(name: String) = color(activity, appAttr(activity, name))
        val surface = solid(app("colorSurface") ?: color(activity, android.R.attr.colorBackground), Color.WHITE)
        val primary = solid(app("colorPrimary") ?: color(activity, android.R.attr.colorAccent), surface)
        val night = activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        fun hex(c: Int?, under: Int? = surface) = solid(c, under)?.let(::rgb)
        val colors = EngageScheme(
            surface = surface?.let(::rgb),
            onSurface = hex(app("colorOnSurface") ?: color(activity, android.R.attr.textColorPrimary)),
            onSurfaceMuted = hex(app("colorOnSurfaceVariant") ?: color(activity, android.R.attr.textColorSecondary)),
            outline = hex(app("colorOutlineVariant")),
            primary = primary?.let(::rgb),
            onPrimary = hex(app("colorOnPrimary"), primary),
        )
        // The app's theme decides what is dark: a light-only app stays light on a phone in dark mode.
        val dark = surface?.let { EngageColorMath.isDark(rgb(it)) } ?: night
        return Auto(colors, EngageShape(font = themeFont(activity)), dark, hex(app("colorError")))
    }

    /** The name of the font the theme sets for all text, when the app ships one. */
    private fun themeFont(activity: Activity): String? {
        for (attr in listOf(appAttr(activity, "fontFamily"), android.R.attr.fontFamily)) {
            if (attr == 0) continue
            val value = TypedValue()
            if (!activity.theme.resolveAttribute(attr, value, false) || value.resourceId == 0) continue
            val name = runCatching {
                if (activity.resources.getResourceTypeName(value.resourceId) == "font") activity.resources.getResourceEntryName(value.resourceId) else null
            }.getOrNull()
            if (name != null) return name
        }
        return null
    }

    fun typeface(activity: Activity, name: String?): Typeface? {
        if (name == null) return null
        if (Build.VERSION.SDK_INT >= 26) {
            val id = activity.resources.getIdentifier(name.lowercase(java.util.Locale.ROOT).replace(' ', '_').replace('-', '_'), "font", activity.packageName)
            if (id != 0) runCatching { return activity.resources.getFont(id) }
        }
        return Typeface.create(name, Typeface.NORMAL)
    }

    /** What the developer declared for one mode: [design] first, then what was changed in [style]. */
    fun mapped(design: EngageDesign?, style: InAppStyle, dark: Boolean): EngageScheme {
        val mode = if (dark) design?.dark else design?.light
        val changed = if (style == FtEngageInApp.DARK) InAppStyle() else style
        val plain = InAppStyle()
        fun own(value: Int, default: Int) = value.takeIf { it != default }
        val surface = solid(mode?.surface ?: design?.surface ?: own(changed.background, plain.background), Color.WHITE)
        val primary = solid(mode?.primary ?: design?.primary ?: own(changed.accent, plain.accent), surface)
        fun hex(c: Int?, under: Int? = surface) = solid(c, under)?.let(::rgb)
        return EngageScheme(
            surface = surface?.let(::rgb),
            onSurface = hex(mode?.onSurface ?: design?.onSurface ?: own(changed.text, plain.text)),
            onSurfaceMuted = hex(mode?.muted ?: design?.muted),
            outline = hex(mode?.outline ?: design?.outline),
            primary = primary?.let(::rgb),
            onPrimary = hex(mode?.onPrimary ?: design?.onPrimary, primary),
        )
    }

    fun shape(design: EngageDesign?, style: InAppStyle) = EngageShape(
        card = design?.radius?.toDouble() ?: style.radiusDp.takeIf { it != InAppStyle().radiusDp }?.toDouble(),
        button = design?.buttonRadius?.toDouble(),
        buttonHeight = design?.buttonHeight?.toDouble(),
        font = design?.font,
        headingFont = design?.headingFont,
        baseSize = design?.baseSize?.toDouble(),
        space = design?.space?.toDouble(),
    )

    fun highContrast(activity: Activity): Boolean {
        val text = runCatching { Settings.Secure.getInt(activity.contentResolver, "high_text_contrast_enabled", 0) == 1 }.getOrDefault(false)
        val colors = Build.VERSION.SDK_INT >= 34 && runCatching {
            (activity.getSystemService(android.app.UiModeManager::class.java)?.contrast ?: 0f) >= 0.5f
        }.getOrDefault(false)
        return text || colors
    }

    fun environment(activity: Activity, design: EngageDesign?, style: InAppStyle, darkStyle: InAppStyle): EngageLookEnv {
        val config = activity.resources.configuration
        val auto = auto(activity)
        return EngageLookEnv(
            width = config.screenWidthDp.toDouble(),
            height = config.screenHeightDp.toDouble(),
            dark = auto.dark,
            highContrast = highContrast(activity),
            reducedMotion = runCatching { Settings.Global.getFloat(activity.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }.getOrDefault(false),
            rtl = config.layoutDirection == View.LAYOUT_DIRECTION_RTL,
            textScale = config.fontScale.toDouble(),
            mappedLight = mapped(design, style, dark = false),
            mappedDark = mapped(design, darkStyle, dark = true),
            mapped = shape(design, if (auto.dark) darkStyle else style),
            auto = auto.colors,
            autoShape = auto.shape,
        )
    }

    /**
     * The app look to report, or null when there is nothing to say. High contrast swaps colours, so nothing is read
     * while it is on: the report must never tell which settings a person uses.
     */
    fun appLook(activity: Activity, design: EngageDesign?, style: InAppStyle, darkStyle: InAppStyle): EngageAppLook? {
        if (highContrast(activity)) return null
        val auto = auto(activity)
        val style1 = if (auto.dark) darkStyle else style
        val mine = mapped(design, style1, auto.dark)
        val declared = shape(design, style1)
        val sources = LinkedHashMap<String, String>()
        fun <T> pick(name: String, own: T?, read: T?): T? {
            val value = own ?: read
            if (value != null) sources[name] = if (own != null) "mapped" else "auto"
            return value
        }
        val colors = LinkedHashMap<String, String>()
        fun put(name: String, own: String?, read: String?) { pick(name, own, read)?.let { colors[name] = it } }
        val a = auto.colors
        put("primary", mine.primary, a.primary)
        put("onPrimary", mine.onPrimary, a.onPrimary)
        put("surface", mine.surface, a.surface)
        put("onSurface", mine.onSurface, a.onSurface)
        put("onSurfaceMuted", mine.onSurfaceMuted, a.onSurfaceMuted)
        put("outline", mine.outline, a.outline)
        put("error", null, auto.error)
        if (colors.isEmpty()) return null
        return EngageAppLook(
            light = colors.takeIf { !auto.dark },
            dark = colors.takeIf { auto.dark },
            family = pick("family", declared.font, auto.shape.font),
            headingFamily = pick("headingFamily", declared.headingFont, auto.shape.headingFont),
            baseSize = pick("baseSize", declared.baseSize, null),
            card = pick("card", declared.card, null),
            button = pick("button", declared.button, null),
            buttonHeight = pick("buttonHeight", declared.buttonHeight, null),
            sources = sources,
        )
    }
}
