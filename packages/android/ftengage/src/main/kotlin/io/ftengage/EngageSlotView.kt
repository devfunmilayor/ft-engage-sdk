package io.ftengage

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.ApplicationInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import java.util.concurrent.Executors

/**
 * A place inside your own screen that the console fills with a banner or a carousel. Give it the full width and let
 * it choose its height; while nothing fills it, it takes no space.
 *
 * ```kotlin
 * column.addView(EngageSlotView(this, engage, "home_top"))
 * ```
 * In Jetpack Compose:
 * ```kotlin
 * AndroidView({ EngageSlotView(it, engage, "home_top") }, Modifier.fillMaxWidth())
 * ```
 *
 * [screen] names the screen in the console. [design], [style] and [darkStyle] are what you would pass to
 * [FtEngageInApp.attach]. [onAction] is told about every button before the SDK acts on it.
 */
@SuppressLint("ViewConstructor")
class EngageSlotView @JvmOverloads constructor(
    context: Context,
    private val engage: FtEngage,
    private val slotId: String,
    private val screen: String? = null,
    private val design: EngageDesign? = null,
    private val style: InAppStyle = InAppStyle(),
    private val darkStyle: InAppStyle? = null,
    private val onAction: ((EngageAction) -> Boolean)? = null,
) : FrameLayout(context) {
    private val main = Handler(Looper.getMainLooper())
    private var stop: (() -> Unit)? = null
    private var message: InAppMessage? = null
    private var drawn: String? = null
    private var tapped: String? = null
    private var sized = 0
    private val watch = object : Runnable {
        override fun run() {
            seen()
            main.postDelayed(this, 500)
        }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        val engine = engage.inApp ?: return
        stop?.invoke()
        stop = engine.onChange { main.post { render() } }
        val first = engage.drawsInApp()
        render()
        work.execute { engine.refresh(force = first) }
        main.postDelayed(watch, 500)
        // An app with slots and no pop-ups still says how it looks and which kind of build it is.
        engage.buildKind = if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) "debug" else "release"
        activity()?.let { activity ->
            val night = darkStyle ?: if (style == InAppStyle()) FtEngageInApp.DARK else style
            runCatching { EngageTheme.appLook(activity, design, style, night) }.getOrNull()?.let { look -> work.execute { engage.reportAppLook(look) } }
        }
    }

    override fun onDetachedFromWindow() {
        stop?.invoke()
        stop = null
        main.removeCallbacks(watch)
        super.onDetachedFromWindow()
    }

    override fun onConfigurationChanged(newConfig: Configuration?) {
        super.onConfigurationChanged(newConfig)
        post { drawn = null; render() }
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        val w = r - l
        if (w > 0) {
            val density = resources.displayMetrics.density
            val h = b - t
            if (w != sized || h > 0) {
                sized = w
                engage.slotSeen(slotId, screen, (w / density).toInt(), (h / density).toInt().takeIf { it > 0 })
            }
        }
    }

    private fun activity(): Activity? {
        var c: Context? = context
        while (c is ContextWrapper) {
            if (c is Activity) return c
            c = c.baseContext
        }
        return null
    }

    internal fun render() {
        val engine = engage.inApp ?: return
        val activity = activity() ?: return
        val m = if (isSlotId(slotId)) engine.slotMessage(slotId) else null
        val key = m?.let { "${it.id}:${it.updatedAt}" }
        if (key == drawn) return
        drawn = key
        message = m
        removeAllViews()
        val design = m?.design ?: return
        val night = darkStyle ?: if (style == InAppStyle()) FtEngageInApp.DARK else style
        var go: (Int) -> Unit = {}
        val host = ActionHost(
            handler = onAction,
            open = { FtEngageInApp.open(activity, it) },
            page = { go(it) },
            copy = { copyToClipboard(activity, it) },
            track = { engage.track(it, mapOf("message" to m.id)) },
            pushPermission = { FtEngageInApp.askForNotifications(activity) },
        )
        fun close() {
            engine.slotClosed(m, tapped == m.id)
        }
        fun press(actions: List<EngageAction>, label: String?) {
            if (!dismissOnly(actions)) {
                tapped = m.id
                engine.slotTapped(m, label)
            }
            runActions(actions, host)
            // Going somewhere keeps the message here: only closing hides it.
            if (actions.any { it is EngageAction.Close }) close()
        }
        val rate = { event: String, value: Int -> engage.track(event, mapOf("message" to m.id, "value" to value)) }
        val look = resolveLook(design, EngageTheme.environment(activity, this.design, style, night))
        val view: View = if (look != null) {
            val card = AdaptiveCard(activity, design, look, m.title, inline = true, onButton = ::press, onRate = rate, onClose = ::close)
            go = { card.go(it) }
            card.background = GradientDrawable().apply {
                setColor(Color.parseColor(look.colors.surface))
                cornerRadius = card.radiusPx
                setStroke(maxOf(1, resources.displayMetrics.density.toInt()), Color.parseColor(look.colors.outline))
            }
            card.clipToOutline = true
            card
        } else {
            // Saved without `adapt`: drawn as saved, as it is over the app.
            val (holder, pager) = FtEngageInApp.slotCard(activity, design, style, night, m.title, ::press, rate, ::close)
            go = { pager?.go(it) }
            holder
        }
        addView(view, LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        engageSensitive = true
    }

    /** Counts the message as shown once half of it can be seen. */
    internal fun seen() {
        val m = message ?: return
        if (!isShown || windowVisibility != View.VISIBLE || width == 0 || height == 0) return
        val part = Rect()
        if (getGlobalVisibleRect(part) && part.width().toLong() * part.height() * 2 >= width.toLong() * height) engage.inApp?.slotShown(m)
    }

    private companion object {
        val work = Executors.newSingleThreadExecutor()
    }
}
