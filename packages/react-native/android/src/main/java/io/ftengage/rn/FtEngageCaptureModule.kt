package io.ftengage.rn

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.text.InputType
import android.text.method.PasswordTransformationMethod
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.view.PixelCopy
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import android.widget.EditText
import android.widget.ImageView
import android.widget.TextView
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.UiThreadUtil
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

private val email = Regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
private val money = Regex("(?:[₦$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR)\\b)\\s?\\d[\\d,.]*(?:\\s\\d[\\d,.]*)*", RegexOption.IGNORE_CASE)
private val moneyDigits = Regex("\\d[\\d,.\\s]*")
private val digits = Regex("\\d(?:[\\d\\s,.\\-/]*\\d)?")

internal fun holdsPersonalData(text: CharSequence?): Boolean {
    val plain = text?.toString()?.trim()?.replace(Regex("\\s+"), " ").orEmpty()
    if (plain.isEmpty()) return false
    val masked = plain
        .replace(email, "•••@•••")
        .replace(money) { m -> m.value.replaceFirst(moneyDigits, "•••") }
        .replace(digits) { m -> if (m.value.count { it.isDigit() } >= 4) m.value.map { if (it.isDigit()) '•' else it }.joinToString("") else m.value }
    return masked != plain
}

private fun sensitive(view: View): Boolean = view.getTag(com.facebook.react.R.id.view_tag_native_id) == "ft-engage-sensitive"

private val secretRun = Regex("\\+?\\(?\\d(?:[\\d ()\\-/.]*\\d)?")
private val date = Regex("\\d{4}[-/.]\\d{1,2}[-/.]\\d{1,2}|\\d{1,2}[-/.]\\d{1,2}[-/.]\\d{2,4}")
private val amount = Regex("\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?|\\d+\\.\\d{1,2}")
private val moneySign = Regex("(?:[₦\$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\b)\\s?$", RegexOption.IGNORE_CASE)
private val secretName = Regex(
    "pass[\\s_-]?(?:word|code|phrase)|\\bpin\\b|\\botp\\b|one.?time|(?:verification|security|sms|reset)\\s?code|\\bcvv\\b|\\bcvc\\b|" +
        "card[\\s_-]?number|expiry|account[\\s_-]?number|\\biban\\b|\\bbvn\\b|\\bnin\\b|\\bssn\\b|social\\s(?:security|insurance)|\\bsin\\b|" +
        "national\\s?id|identi(?:ty|fication)\\s?number|\\bid\\s?number|passport|licen[cs]e\\s?number|\\btax\\s?id|voter|date of birth|secret|e-?mail|phone",
    RegexOption.IGNORE_CASE,
)

/** Passwords, codes, identity, card and account numbers, email addresses and phone numbers. Nothing else. */
internal fun holdsSecrets(text: CharSequence?): Boolean {
    val plain = text?.toString().orEmpty()
    if (email.containsMatchIn(plain)) return true
    return secretRun.findAll(plain).any { m ->
        val run = m.value
        run.count { it.isDigit() } >= 6 && !date.matches(run) && !amount.matches(run) && !moneySign.containsMatchIn(plain.substring(0, m.range.first))
    }
}

private fun hideInput(view: EditText): Boolean {
    val variation = view.inputType and InputType.TYPE_MASK_VARIATION
    val kind = view.inputType and InputType.TYPE_MASK_CLASS
    val secret = view.transformationMethod is PasswordTransformationMethod || kind == InputType.TYPE_CLASS_PHONE ||
        (kind == InputType.TYPE_CLASS_TEXT && variation in setOf(InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS))
    val label = listOfNotNull(view.hint, view.contentDescription).joinToString(" ")
    val value = view.text?.toString().orEmpty().replace(" ", "")
    return secret || secretName.containsMatchIn(label) || holdsSecrets(view.text) || (label.isBlank() && value.length >= 3 && value.all { it.isDigit() })
}

private fun alwaysHidden(view: View, level: String): Boolean {
    if (view is EditText && level == "sensitive") return sensitive(view) || hideInput(view)
    if (sensitive(view) || view is EditText || view is WebView || view is SurfaceView || view is TextureView) return true
    val name = view.javaClass.name
    return listOf("MapView", "PlayerView", "VideoView", "PreviewView", "Camera").any { name.contains(it) }
}

internal fun maskRects(root: View, level: String): List<Rect> {
    val rects = ArrayList<Rect>()
    fun visit(view: View) {
        if (view.visibility != View.VISIBLE || view.alpha < 0.01f || view.width == 0 || view.height == 0) return
        val at = IntArray(2)
        view.getLocationInWindow(at)
        val rect = Rect(at[0], at[1], at[0] + view.width, at[1] + view.height)
        if (alwaysHidden(view, level)) {
            rects += rect
            return
        }
        when {
            view is EditText -> Unit
            view is TextView && level == "sensitive" -> if (holdsSecrets(view.text)) rects += rect
            view is TextView -> if (level != "inputs" || holdsPersonalData(view.text)) rects += rect
            level == "structure" && (view is ImageView || view.javaClass.name.contains("ImageView")) -> rects += rect
        }
        if (view is ViewGroup) for (i in 0 until view.childCount) visit(view.getChildAt(i))
    }
    visit(root)
    return rects
}

private fun averageHash(grey: IntArray): String {
    val mean = grey.sum() / 64.0
    var bits = 0UL
    for (v in grey) bits = (bits shl 1) or (if (v >= mean) 1UL else 0UL)
    return bits.toString(16).padStart(16, '0')
}

/**
 * Masked screen capture for FT.Engage replay in React Native. The same rules as the Android SDK: inputs, views with
 * nativeID "ft-engage-sensitive", web views, video and maps are painted over, and text holding personal data is
 * covered. A frame whose masking fails or runs late is never returned.
 */
class FtEngageCaptureModule(context: ReactApplicationContext) : ReactContextBaseJavaModule(context) {
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()

    override fun getName() = "FtEngageCapture"

    @ReactMethod
    fun capture(level: String, width: Double, budgetMs: Double, promise: Promise) {
        val activity = reactApplicationContext.currentActivity ?: return promise.resolve(null)
        UiThreadUtil.runOnUiThread {
            try {
                val window = activity.window ?: return@runOnUiThread promise.resolve(null)
                val decor = window.decorView
                if (decor.width == 0 || decor.height == 0) return@runOnUiThread promise.resolve(null)
                val started = System.currentTimeMillis()
                val masks = maskRects(decor, level)
                val scale = width.toFloat() / decor.width
                val bitmap = Bitmap.createBitmap(width.toInt(), (decor.height * scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
                val finish = { ok: Boolean ->
                    if (!ok) promise.resolve(null) else work.execute { promise.resolve(compose(bitmap, masks, scale, started, budgetMs.toLong())) }
                }
                if (Build.VERSION.SDK_INT >= 26) {
                    PixelCopy.request(window, bitmap, { r -> finish(r == PixelCopy.SUCCESS) }, main)
                } else {
                    Canvas(bitmap).apply { scale(scale, scale) }.also { decor.draw(it) }
                    finish(true)
                }
            } catch (e: Throwable) {
                promise.resolve(null)
            }
        }
    }

    private fun compose(bitmap: Bitmap, masks: List<Rect>, scale: Float, started: Long, budgetMs: Long) = try {
        val canvas = Canvas(bitmap)
        val ink = Paint().apply { color = Color.rgb(21, 23, 28); isAntiAlias = true }
        for (r in masks) canvas.drawRoundRect(RectF(r.left * scale - 1, r.top * scale - 1, r.right * scale + 1, r.bottom * scale + 1), 4f, 4f, ink)
        if (System.currentTimeMillis() - started > budgetMs) {
            null
        } else {
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 60, out)
            val tiny = Bitmap.createScaledBitmap(bitmap, 8, 8, true)
            val grey = IntArray(64) { i -> tiny.getPixel(i % 8, i / 8).let { (Color.red(it) * 3 + Color.green(it) * 6 + Color.blue(it)) / 10 } }
            Arguments.createMap().apply {
                putString("data", Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP))
                putString("mime", "image/jpeg")
                putInt("width", bitmap.width)
                putInt("height", bitmap.height)
                putString("hash", averageHash(grey))
                putString("kind", "image")
            }
        }
    } catch (e: Throwable) {
        null
    } finally {
        bitmap.recycle()
    }

    @ReactMethod
    fun integrityChecks(signatureSha256: String?, promise: Promise) {
        Thread({
            val out = Arguments.createArray()
            runCatching { RnIntegrity.checks(reactApplicationContext, signatureSha256) }.getOrDefault(emptyList()).forEach { out.pushString(it) }
            promise.resolve(out)
        }, "ft-engage-integrity").start()
    }

    @ReactMethod
    fun integrityToken(nonce: String, cloudProjectNumber: Double, promise: Promise) {
        val present = runCatching { Class.forName("com.google.android.play.core.integrity.IntegrityManagerFactory") }.isSuccess
        if (!present || cloudProjectNumber <= 0) return promise.resolve(null)
        Thread({
            val token = runCatching { RnPlayIntegrity.token(reactApplicationContext, cloudProjectNumber.toLong(), nonce) }.getOrNull()
            promise.resolve(token?.let { Arguments.createMap().apply { putString("kind", "play_integrity"); putString("value", it) } })
        }, "ft-engage-integrity").start()
    }

    @ReactMethod
    fun integrityVerified(promise: Promise) = promise.resolve(null)

    @ReactMethod
    fun appId(promise: Promise) = promise.resolve(reactApplicationContext.packageName)

    @ReactMethod
    fun installSource(promise: Promise) = PlayInstallReferrer.read(reactApplicationContext) { referrer ->
        promise.resolve(Arguments.createMap().apply { if (referrer != null) putString("referrer", referrer) })
    }
}
