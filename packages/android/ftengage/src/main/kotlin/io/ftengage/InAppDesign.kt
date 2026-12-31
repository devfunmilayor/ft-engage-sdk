package io.ftengage

import android.graphics.Color
import org.json.JSONArray
import org.json.JSONObject
import java.net.URI
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

/** What a button, image area or rating does. Handle them with `onAction`; the SDK handles the rest itself. */
sealed class EngageAction {
    /** Open a screen of your app. [route] is what you registered, such as `/transfer/:id`; [params] fills the `:name` parts. */
    data class OpenScreen(val route: String, val params: Map<String, String> = emptyMap()) : EngageAction()
    data class OpenUrl(val url: String) : EngageAction()
    data class DeepLink(val url: String) : EngageAction()
    object Close : EngageAction()
    object PushPermission : EngageAction()
    object OpenChat : EngageAction()
    data class Track(val event: String) : EngageAction()
    data class Copy(val value: String) : EngageAction()
    data class Page(val page: Int) : EngageAction()

    companion object {
        private val BLOCKED = listOf("javascript:", "data:", "vbscript:", "file:")
        private val EVENT = Regex("^[a-z][a-z0-9_.]{0,63}$")

        /** True for an address the SDK will open: https, or an app's own scheme; never script or file addresses. */
        internal fun openable(raw: String): Boolean {
            val v = raw.trim()
            if (BLOCKED.any { v.lowercase().startsWith(it) }) return false
            val uri = runCatching { URI(v) }.getOrNull() ?: return false
            return !uri.scheme.isNullOrEmpty() && v.length <= 1024
        }

        internal fun parse(raw: Any?): EngageAction? {
            val j = raw as? JSONObject ?: return null
            return when (j.opt("type")) {
                "openScreen" -> (j.opt("route") as? String)?.takeIf { it.startsWith("/") }?.let { route ->
                    OpenScreen(route, j.optJSONObject("params")?.let { p -> p.keys().asSequence().mapNotNull { k -> (p.opt(k) as? String)?.let { k to it } }.toMap() } ?: emptyMap())
                }
                "openUrl" -> (j.opt("url") as? String)?.takeIf(::openable)?.let(::OpenUrl)
                "deepLink" -> (j.opt("url") as? String)?.takeIf(::openable)?.let(::DeepLink)
                "close" -> Close
                "pushPermission" -> PushPermission
                "openChat" -> OpenChat
                "track" -> (j.opt("event") as? String)?.takeIf { EVENT.matches(it) }?.let(::Track)
                "copy" -> (j.opt("value") as? String)?.takeIf { it.isNotEmpty() }?.let(::Copy)
                "page" -> (j.opt("page") as? Int)?.takeIf { it in 0..4 }?.let(::Page)
                else -> null
            }
        }

        internal fun parseAll(raw: JSONArray?): List<EngageAction> = raw?.let { a -> (0 until a.length()).mapNotNull { parse(a.opt(it)) } } ?: emptyList()
    }
}

internal data class Hotspot(val x: Float, val y: Float, val w: Float, val h: Float, val label: String?, val actions: List<EngageAction>)

internal sealed class DesignBlock {
    data class Heading(val text: String) : DesignBlock()
    data class Body(val text: String) : DesignBlock()
    data class Image(val url: String, val alt: String?, val aspect: String, val hotspots: List<Hotspot>) : DesignBlock()
    data class Button(val label: String, val style: String, val actions: List<EngageAction>) : DesignBlock()
    object Divider : DesignBlock()
    data class Spacer(val size: Int) : DesignBlock()
    data class Rating(val kind: String, val event: String?, val label: String?) : DesignBlock()
    data class Countdown(val until: Long, val label: String?) : DesignBlock()
    data class Code(val code: String, val label: String?) : DesignBlock()
}

/** Colours and shape a message sets for itself; anything missing falls back to the app's [InAppStyle]. */
internal data class DesignStyle(
    val background: Int? = null,
    val text: Int? = null,
    val accent: Int? = null,
    val buttonText: Int? = null,
    val radius: Int? = null,
    val overlay: Float? = null,
    val dismissOnTapOutside: Boolean? = null,
    val closeButton: Boolean? = null,
    val animation: String? = null,
    val dark: DarkColors? = null,
    /** The same colours as written, for designs that match the app. */
    val backgroundHex: String? = null,
    val textHex: String? = null,
    val accentHex: String? = null,
    val buttonTextHex: String? = null,
)

/** Colours a design uses in dark mode. Each pair is there whole or not at all. */
internal data class DarkColors(val background: String? = null, val text: String? = null, val accent: String? = null, val buttonText: String? = null)

/** Where one block sits, used by designs that match the app. Neighbours with the same [row] sit side by side. */
internal data class BlockLayout(val align: String? = null, val row: Int? = null, val font: InAppFont? = null, val box: InAppBlockBox? = null)

/** A version 2 design: a layout, pages of blocks, a style and, for custom messages, the app's own payload. */
class InAppDesign internal constructor(
    val layout: String,
    val position: InAppPosition?,
    internal val pages: List<List<DesignBlock>>,
    val custom: Map<String, Any?>?,
    internal val style: DesignStyle,
    /** 1 when the message is designed to match your app. Null draws it as it was saved. */
    internal val adapt: Int? = null,
    /** Alignment and columns, per page and block, in the order of [pages]. */
    internal val layouts: List<List<BlockLayout>> = emptyList(),
    /** The size chosen in the console; null draws it at its usual size. */
    val size: InAppSize? = null,
) {
    internal fun blockLayout(page: Int, block: Int): BlockLayout = layouts.getOrNull(page)?.getOrNull(block) ?: BlockLayout()


    companion object {
        private val LAYOUTS = setOf("modal", "banner", "sheet", "fullscreen", "carousel", "image", "custom")

        private fun colour(raw: Any?): Int? = (raw as? String)?.takeIf { Regex("^#[0-9A-Fa-f]{6}$").matches(it) }?.let { Color.parseColor(it) }

        private fun https(raw: Any?): String? {
            val v = raw as? String ?: return null
            val uri = runCatching { URI(v) }.getOrNull() ?: return null
            return if (uri.scheme == "https" && !uri.host.isNullOrEmpty()) v else null
        }

        private fun time(raw: String): Long? = listOf("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'").firstNotNullOfOrNull { pattern ->
            runCatching { SimpleDateFormat(pattern, Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.parse(raw)?.time }.getOrNull()
        }

        private fun fraction(j: JSONObject, k: String) = (j.opt(k) as? Number)?.toFloat()?.coerceIn(0f, 1f)

        private fun block(raw: Any?): DesignBlock? {
            val j = raw as? JSONObject ?: return null
            return when (j.opt("type")) {
                "heading" -> (j.opt("text") as? String)?.takeIf { it.isNotEmpty() }?.let { DesignBlock.Heading(it) }
                "text" -> (j.opt("text") as? String)?.takeIf { it.isNotEmpty() }?.let { DesignBlock.Body(it) }
                "image" -> https(j.opt("url"))?.let { url ->
                    val spots = j.optJSONArray("hotspots")?.let { a ->
                        (0 until a.length()).mapNotNull { i ->
                            val h = a.optJSONObject(i) ?: return@mapNotNull null
                            val acts = EngageAction.parseAll(h.optJSONArray("actions")).takeIf { it.isNotEmpty() } ?: return@mapNotNull null
                            Hotspot(fraction(h, "x") ?: return@mapNotNull null, fraction(h, "y") ?: return@mapNotNull null, fraction(h, "w") ?: return@mapNotNull null, fraction(h, "h") ?: return@mapNotNull null, h.opt("label") as? String, acts)
                        }.take(4)
                    } ?: emptyList()
                    DesignBlock.Image(url, (j.opt("alt") as? String)?.takeIf { it.isNotBlank() }, (j.opt("aspect") as? String)?.takeIf { it in setOf("wide", "square", "tall", "fit") } ?: "wide", spots)
                }
                "button" -> {
                    val label = (j.opt("label") as? String)?.takeIf { it.isNotEmpty() } ?: return null
                    val acts = EngageAction.parseAll(j.optJSONArray("actions")).take(3).takeIf { it.isNotEmpty() } ?: return null
                    DesignBlock.Button(label, (j.opt("style") as? String)?.takeIf { it in setOf("primary", "secondary", "text") } ?: "primary", acts)
                }
                "divider" -> DesignBlock.Divider
                "spacer" -> DesignBlock.Spacer(((j.opt("size") as? Int) ?: 16).coerceIn(4, 48))
                "rating" -> DesignBlock.Rating(if (j.opt("kind") == "emoji") "emoji" else "stars", (j.opt("event") as? String)?.takeIf { Regex("^[a-z][a-z0-9_.]{0,63}$").matches(it) }, j.opt("label") as? String)
                "countdown" -> (j.opt("until") as? String)?.let(::time)?.let { DesignBlock.Countdown(it, j.opt("label") as? String) }
                "code" -> (j.opt("code") as? String)?.takeIf { it.isNotEmpty() }?.let { DesignBlock.Code(it, j.opt("label") as? String) }
                else -> null
            }
        }

        private fun map(j: JSONObject): Map<String, Any?> = j.keys().asSequence().associateWith { k -> value(j.opt(k)) }

        private fun value(v: Any?): Any? = when (v) {
            is JSONObject -> map(v)
            is JSONArray -> (0 until v.length()).map { value(v.opt(it)) }
            JSONObject.NULL -> null
            else -> v
        }

        private fun blockLayout(raw: Any?, block: DesignBlock): BlockLayout {
            val j = raw as? JSONObject
            val align = (j?.opt("align") as? String)?.takeIf { it in setOf("start", "center", "end", "justify") && (it != "justify" || block is DesignBlock.Body) }
            val worded = block !is DesignBlock.Image && block !is DesignBlock.Spacer && block != DesignBlock.Divider
            return BlockLayout(align, (j?.opt("row") as? Int)?.takeIf { it in 1..12 }, InAppFont.parse(j?.opt("font")).takeIf { worded }, InAppBlockBox.parse(j?.optJSONObject("box")))
        }

        private fun darkColors(raw: JSONObject?): DarkColors? {
            val j = raw ?: return null
            fun pair(a: String, b: String): Pair<String?, String?> {
                val x = EngageColorMath.parse(j.opt(a) as? String)
                val y = EngageColorMath.parse(j.opt(b) as? String)
                return if (x != null && y != null) x to y else null to null
            }
            val surface = pair("background", "text")
            val brand = pair("accent", "buttonText")
            return DarkColors(surface.first, surface.second, brand.first, brand.second).takeIf { it != DarkColors() }
        }

        /** Reads a design from the feed; null when it is missing or unusable, so the plain card is drawn instead. */
        fun parse(raw: JSONObject?): InAppDesign? {
            val j = raw ?: return null
            val layout = (j.opt("layout") as? String)?.takeIf { it in LAYOUTS } ?: return null
            val pagesRaw = j.optJSONArray("pages") ?: return null
            val read = (0 until minOf(pagesRaw.length(), 5)).mapNotNull { i ->
                pagesRaw.optJSONObject(i)?.optJSONArray("blocks")?.let { b ->
                    (0 until minOf(b.length(), 12)).mapNotNull { n -> block(b.opt(n))?.let { it to blockLayout(b.opt(n), it) } }
                }
            }.filter { it.isNotEmpty() }
            val pages = read.map { page -> page.map { it.first } }
            if (pages.isEmpty() && j.optJSONObject("custom") == null) return null
            val s = j.optJSONObject("style")
            val style = DesignStyle(
                colour(s?.opt("background")), colour(s?.opt("text")), colour(s?.opt("accent")), colour(s?.opt("buttonText")),
                (s?.opt("radius") as? Int)?.coerceIn(0, 32), (s?.opt("overlay") as? Number)?.toFloat()?.coerceIn(0f, 0.9f),
                s?.opt("dismissOnTapOutside") as? Boolean, s?.opt("closeButton") as? Boolean,
                (s?.opt("animation") as? String)?.takeIf { it in setOf("fade", "slide", "pop", "none") },
                darkColors(s?.optJSONObject("dark")),
                EngageColorMath.parse(s?.opt("background") as? String), EngageColorMath.parse(s?.opt("text") as? String),
                EngageColorMath.parse(s?.opt("accent") as? String), EngageColorMath.parse(s?.opt("buttonText") as? String),
            )
            return InAppDesign(layout, InAppPosition.entries.firstOrNull { it.wire == j.opt("position") }, pages, j.optJSONObject("custom")?.let(::map), style,
                if (j.opt("adapt") == 1) 1 else null, read.map { page -> page.map { it.second } },
                InAppSize.parse(j.optJSONObject("size")),
            )
        }
    }
}
