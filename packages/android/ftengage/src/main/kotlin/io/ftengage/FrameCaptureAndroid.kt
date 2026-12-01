package io.ftengage

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.PixelCopy
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import android.widget.EditText
import android.widget.ImageView
import android.widget.TextView
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

private val SPACE = Regex("\\s+")

internal fun holdsPersonalData(text: CharSequence?): Boolean {
    val plain = text?.toString()?.replace(SPACE, " ")?.trim().orEmpty()
    if (plain.isEmpty()) return false
    return redactText(plain, 100_000) != plain
}

private fun alwaysHidden(view: View): Boolean {
    if (view.engageSensitive || view is EditText || view is WebView || view is SurfaceView || view is TextureView) return true
    val name = view.javaClass.name
    return listOf("MapView", "PlayerView", "VideoView", "PreviewView").any { name.contains(it) }
}

private fun windowRect(view: View): Rect {
    val at = IntArray(2)
    view.getLocationInWindow(at)
    return Rect(at[0], at[1], at[0] + view.width, at[1] + view.height)
}

private fun Any.call(name: String): Any? = javaClass.methods.firstOrNull { it.name == name && it.parameterCount == 0 }?.invoke(this)

/** Reads Jetpack Compose semantics. False when they cannot be read, so the caller covers the whole area. */
private fun composeRects(view: View, level: PrivacyLevel, out: MutableList<Rect>): Boolean = try {
    val owner = view.call("getSemanticsOwner") ?: throw IllegalStateException()
    val root = owner.call("getUnmergedRootSemanticsNode") ?: throw IllegalStateException()
    fun walk(node: Any) {
        val names = HashMap<String, Any?>()
        (node.call("getConfig") as? Iterable<*>)?.forEach { entry ->
            val e = entry as Map.Entry<*, *>
            (e.key?.call("getName") as? String)?.let { names[it] = e.value }
        }
        val b = node.call("getBoundsInWindow")
        val rect = if (b == null) null else Rect(
            (b.call("getLeft") as Float).toInt(), (b.call("getTop") as Float).toInt(),
            (b.call("getRight") as Float).toInt(), (b.call("getBottom") as Float).toInt(),
        )
        val text = (names["Text"] as? List<*>)?.joinToString(" ")
        when {
            rect == null -> Unit
            "EditableText" in names || "Password" in names -> out += rect
            text != null && (level != PrivacyLevel.INPUTS || holdsPersonalData(text)) -> out += rect
        }
        (node.call("getChildren") as? List<*>)?.forEach { it?.let(::walk) }
    }
    walk(root)
    true
} catch (e: Throwable) {
    false
}

/**
 * The areas to paint over, in window pixels. Default-deny: inputs, sensitive views, web views, video, maps and
 * camera previews are always covered, and text holding personal data is covered at the default level. A Compose
 * area whose semantics cannot be read is covered whole.
 */
fun maskRects(root: View, level: PrivacyLevel): List<Rect> {
    val rects = ArrayList<Rect>()
    fun visit(view: View) {
        if (view.visibility != View.VISIBLE || view.alpha < 0.01f || view.width == 0 || view.height == 0) return
        val rect = windowRect(view)
        if (alwaysHidden(view)) {
            rects += rect
            return
        }
        if (view.javaClass.name.contains("AndroidComposeView")) {
            if (!composeRects(view, level, rects)) rects += rect
            return
        }
        when {
            view is TextView -> if (level != PrivacyLevel.INPUTS || holdsPersonalData(view.text)) rects += rect
            view is ImageView && level == PrivacyLevel.STRUCTURE -> rects += rect
        }
        if (view is ViewGroup) for (i in 0 until view.childCount) visit(view.getChildAt(i))
    }
    visit(root)
    return rects
}

object FrameCapture {
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()

    /** Takes a masked frame of [activity]. Calls back with null, and nothing is sent, when masking fails or runs late. */
    fun take(activity: Activity, config: FrameConfig, done: (CapturedFrame?) -> Unit) {
        val window = activity.window ?: return done(null)
        val decor = window.decorView
        if (decor.width == 0 || decor.height == 0) return done(null)
        val started = System.currentTimeMillis()
        val masks = try {
            maskRects(decor, config.level)
        } catch (e: Throwable) {
            return done(null)
        }
        val scale = config.width.toFloat() / decor.width
        val bitmap = Bitmap.createBitmap(config.width, (decor.height * scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
        val finish = { ok: Boolean ->
            if (!ok) {
                done(null)
            } else {
                work.execute { done(compose(bitmap, masks, scale, started, config)) }
            }
        }
        if (Build.VERSION.SDK_INT >= 26) {
            try {
                PixelCopy.request(window, bitmap, { result -> finish(result == PixelCopy.SUCCESS) }, main)
            } catch (e: Throwable) {
                done(null)
            }
        } else {
            try {
                val canvas = Canvas(bitmap)
                canvas.scale(scale, scale)
                decor.draw(canvas)
                finish(true)
            } catch (e: Throwable) {
                done(null)
            }
        }
    }

    private fun compose(bitmap: Bitmap, masks: List<Rect>, scale: Float, started: Long, config: FrameConfig): CapturedFrame? = try {
        val canvas = Canvas(bitmap)
        val ink = Paint().apply { color = Color.rgb(21, 23, 28); isAntiAlias = true }
        for (r in masks) {
            canvas.drawRoundRect(RectF(r.left * scale - 1, r.top * scale - 1, r.right * scale + 1, r.bottom * scale + 1), 4f, 4f, ink)
        }
        if (System.currentTimeMillis() - started > config.maskBudgetMs) {
            null
        } else {
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 60, out)
            val tiny = Bitmap.createScaledBitmap(bitmap, 8, 8, true)
            val grey = IntArray(64) { i ->
                val c = tiny.getPixel(i % 8, i / 8)
                (Color.red(c) * 3 + Color.green(c) * 6 + Color.blue(c)) / 10
            }
            CapturedFrame(out.toByteArray(), "image/jpeg", bitmap.width, bitmap.height, averageHash(grey))
        }
    } catch (e: Throwable) {
        null
    } finally {
        bitmap.recycle()
    }
}
