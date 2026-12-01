package io.ftengage

import android.app.Activity
import android.app.Application
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference
import java.net.URL
import java.util.concurrent.Executors

/** Colours and shape for in-app messages. */
data class InAppStyle(
    val accent: Int = Color.rgb(92, 92, 246),
    val background: Int = Color.WHITE,
    val text: Int = Color.rgb(20, 22, 28),
    val radiusDp: Float = 16f,
)

/** Draws in-app messages built in the console over your activities. Works with Views and Jetpack Compose alike. */
object FtEngageInApp {
    private val main = Handler(Looper.getMainLooper())
    private val images = Executors.newSingleThreadExecutor()
    private var current: WeakReference<Activity>? = null
    private var overlay: WeakReference<View>? = null
    private var stop: (() -> Unit)? = null

    /** Starts drawing messages for [engage]. Call once, in `Application.onCreate`, after `FtEngageAndroid.start`. */
    fun attach(engage: FtEngage, application: Application, style: InAppStyle = InAppStyle()) {
        val engine = engage.inApp ?: return
        stop?.invoke()
        stop = engine.subscribe { message -> main.post { present(message, engine, style) } }
        application.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityResumed(a: Activity) {
                current = WeakReference(a)
                images.execute { engine.refresh() }
            }
            override fun onActivityPaused(a: Activity) {}
            override fun onActivityCreated(a: Activity, b: Bundle?) {}
            override fun onActivityStarted(a: Activity) {}
            override fun onActivityStopped(a: Activity) {}
            override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: Activity) {}
        })
        images.execute { engine.refresh(force = true) }
    }

    private fun present(m: InAppMessage, engine: InAppEngine, style: InAppStyle) {
        val activity = current?.get() ?: return
        val root = activity.window?.decorView as? ViewGroup ?: return
        overlay?.get()?.let { (it.parent as? ViewGroup)?.removeView(it) }
        val density = activity.resources.displayMetrics.density
        fun dp(v: Float) = (v * density).toInt()
        val close = { how: String ->
            overlay?.get()?.let { (it.parent as? ViewGroup)?.removeView(it) }
            if (how == "clicked") {
                engine.clicked(m)
                m.actionUrl?.takeUnless { it.trim().lowercase().startsWith("javascript:") || it.trim().lowercase().startsWith("data:") }?.let { url ->
                    runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
                }
            } else {
                engine.dismissed(m)
            }
        }
        val card = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20f), dp(20f), dp(20f), dp(20f))
            background = GradientDrawable().apply { setColor(style.background); cornerRadius = style.radiusDp * density }
            elevation = dp(12f).toFloat()
            isClickable = true
        }
        for (part in m.parts) {
            val view: View? = when (part) {
                InAppPart.IMAGE -> m.imageUrl?.let { url ->
                    ImageView(activity).apply {
                        scaleType = ImageView.ScaleType.CENTER_CROP
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(160f)).apply { bottomMargin = dp(12f) }
                        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                        images.execute {
                            val bitmap = runCatching { URL(url).openStream().use { BitmapFactory.decodeStream(it) } }.getOrNull()
                            if (bitmap != null) main.post { setImageBitmap(bitmap) }
                        }
                    }
                }
                InAppPart.TITLE -> TextView(activity).apply {
                    text = m.title
                    setTextColor(style.text)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
                    typeface = Typeface.DEFAULT_BOLD
                    isFocusable = true
                    setPadding(0, 0, dp(28f), dp(6f))
                    if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
                }
                InAppPart.BODY -> TextView(activity).apply {
                    text = m.body
                    setTextColor(style.text)
                    alpha = 0.85f
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                    setPadding(0, 0, 0, dp(12f))
                }
                InAppPart.BUTTON -> m.buttonLabel?.let { label ->
                    Button(activity).apply {
                        text = label
                        isAllCaps = false
                        setTextColor(Color.WHITE)
                        background = GradientDrawable().apply { setColor(style.accent); cornerRadius = dp(10f).toFloat() }
                        minHeight = dp(48f)
                        setOnClickListener { close("clicked") }
                    }
                }
            }
            view?.let(card::addView)
        }
        val closeButton = TextView(activity).apply {
            text = "×"
            contentDescription = "Close"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
            setTextColor(style.text)
            alpha = 0.6f
            gravity = Gravity.CENTER
            minWidth = dp(48f)
            minHeight = dp(48f)
            setOnClickListener { close("dismissed") }
        }
        val holder = FrameLayout(activity).apply {
            addView(card, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
            addView(closeButton, FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.END or Gravity.TOP))
        }
        val modal = m.layout == InAppLayout.MODAL
        val gravity = when (m.position) {
            InAppPosition.TOP -> Gravity.TOP
            InAppPosition.CENTER -> Gravity.CENTER_VERTICAL
            InAppPosition.BOTTOM -> Gravity.BOTTOM
        } or Gravity.CENTER_HORIZONTAL
        val layer = FrameLayout(activity).apply {
            setPadding(dp(16f), dp(40f), dp(16f), dp(24f))
            if (modal) {
                setBackgroundColor(Color.argb(115, 0, 0, 0))
                isClickable = true
                setOnClickListener { close("dismissed") }
            }
            addView(holder, FrameLayout.LayoutParams(dp(420f).coerceAtMost(resources.displayMetrics.widthPixels - dp(32f)), ViewGroup.LayoutParams.WRAP_CONTENT, gravity))
        }
        root.addView(layer, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, if (modal) ViewGroup.LayoutParams.MATCH_PARENT else ViewGroup.LayoutParams.WRAP_CONTENT))
        layer.engageSensitive = true
        overlay = WeakReference(layer)
        if (!reduceMotion(activity)) {
            holder.alpha = 0f
            holder.translationY = dp(8f).toFloat()
            holder.animate().alpha(1f).translationY(0f).setDuration(220).start()
        }
        engine.shown(m)
    }

    private fun reduceMotion(activity: Activity): Boolean =
        runCatching { android.provider.Settings.Global.getFloat(activity.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }.getOrDefault(false)

}
