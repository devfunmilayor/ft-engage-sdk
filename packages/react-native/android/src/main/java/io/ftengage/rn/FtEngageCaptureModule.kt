package io.ftengage.rn

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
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

internal fun holdsSecrets(text: CharSequence?): Boolean = sensitiveSpans(text?.toString().orEmpty()).isNotEmpty()

private fun hideInput(view: EditText): Boolean {
    val variation = view.inputType and InputType.TYPE_MASK_VARIATION
    val kind = view.inputType and InputType.TYPE_MASK_CLASS
    val secret = view.transformationMethod is PasswordTransformationMethod || kind == InputType.TYPE_CLASS_PHONE ||
        (kind == InputType.TYPE_CLASS_TEXT && variation in setOf(InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS))
    val label = listOfNotNull(view.hint, view.contentDescription).joinToString(" ")
    return hideField(view.text?.toString().orEmpty(), label, secret)
}

private fun alwaysHidden(view: View, level: String): Boolean {
    if (view is EditText && level == "sensitive") return sensitive(view) || hideInput(view)
    if (sensitive(view) || view is EditText || view is WebView || view is SurfaceView || view is TextureView) return true
    val name = view.javaClass.name
    return listOf("MapView", "PlayerView", "VideoView", "PreviewView", "Camera").any { name.contains(it) }
}

internal fun maskAreas(root: View, level: String, showAmounts: Boolean): List<MaskArea> {
    val areas = ArrayList<MaskArea>()
    fun visit(view: View) {
        if (view.visibility != View.VISIBLE || view.alpha < 0.01f || view.width == 0 || view.height == 0) return
        val at = IntArray(2)
        view.getLocationInWindow(at)
        val rect = Rect(at[0], at[1], at[0] + view.width, at[1] + view.height)
        if (alwaysHidden(view, level)) {
            areas += MaskArea(rect, if (view is EditText) MaskKind.FIELD else MaskKind.SURFACE)
            return
        }
        when {
            view is EditText -> {
                val value = view.text?.toString().orEmpty()
                val label = listOfNotNull(view.hint, view.contentDescription).joinToString(" ")
                if (!showAmounts && value.isNotBlank() && (amountLabel(label) || amountSpans(value).isNotEmpty())) areas += MaskArea(rect, MaskKind.FIELD)
            }
            view is TextView && level == "sensitive" -> {
                if (holdsSecrets(view.text)) areas += MaskArea(rect, MaskKind.TEXT)
                else if (!showAmounts && amountSpans(view.text?.toString().orEmpty()).isNotEmpty()) areas += MaskArea(rect, MaskKind.AMOUNT)
            }
            view is TextView -> if (level != "inputs" || holdsPersonalData(view.text)) areas += MaskArea(rect, MaskKind.TEXT)
            level == "structure" && (view is ImageView || view.javaClass.name.contains("ImageView")) -> areas += MaskArea(rect, MaskKind.IMAGE)
        }
        if (view is ViewGroup) for (i in 0 until view.childCount) visit(view.getChildAt(i))
    }
    visit(root)
    return areas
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
    fun capture(level: String, width: Double, budgetMs: Double, showAmounts: Boolean, promise: Promise) {
        val activity = reactApplicationContext.currentActivity ?: return promise.resolve(null)
        UiThreadUtil.runOnUiThread {
            try {
                val window = activity.window ?: return@runOnUiThread promise.resolve(null)
                val decor = window.decorView
                if (decor.width == 0 || decor.height == 0) return@runOnUiThread promise.resolve(null)
                val started = System.currentTimeMillis()
                val masks = maskAreas(decor, level, showAmounts)
                val scale = width.toFloat() / decor.width
                val bitmap = Bitmap.createBitmap(width.toInt(), (decor.height * scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
                val finish = { ok: Boolean ->
                    if (!ok) promise.resolve(null) else work.execute { promise.resolve(compose(bitmap, masks, scale, scale * activity.resources.displayMetrics.density, started, budgetMs.toLong())) }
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

    private fun compose(bitmap: Bitmap, masks: List<MaskArea>, scale: Float, density: Float, started: Long, budgetMs: Long) = try {
        val shapes = paintSkeletons(bitmap, masks, scale, density)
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
                putArray("masks", Arguments.createArray().apply {
                    for (shape in shapes.take(100)) pushMap(Arguments.createMap().apply {
                        putString("k", shape.kind.wire)
                        putInt("x", shape.x)
                        putInt("y", shape.y)
                        putInt("w", shape.width)
                        putInt("h", shape.height)
                        putInt("r", shape.radius)
                    })
                })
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
