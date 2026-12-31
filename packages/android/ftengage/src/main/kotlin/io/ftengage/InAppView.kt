package io.ftengage

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.lang.ref.WeakReference
import java.util.concurrent.Executors

/** Colours and shape for in-app messages. A message's own style, set in the console, is laid over these. */
data class InAppStyle(
    val accent: Int = Color.rgb(92, 92, 246),
    val background: Int = Color.WHITE,
    val text: Int = Color.rgb(20, 22, 28),
    val radiusDp: Float = 16f,
)

internal class InAppControls(
    val engine: InAppEngine,
    val track: (String, Map<String, Any?>) -> Unit,
    val style: InAppStyle,
    val dark: InAppStyle,
    val onAction: ((EngageAction) -> Boolean)?,
    val onCustom: ((Map<String, Any?>) -> Unit)?,
    val design: EngageDesign? = null,
    /** Told just before the SDK asks for notification permission, so the answer can be reported. */
    val onAskPermission: (Activity) -> Unit = {},
)

/**
 * The permission dialog and the settings screen give no callback to a library, so the answer is read when the app's
 * screen comes back, and reported only if this SDK did the asking.
 */
internal class PermissionAnswer {
    private var report: (() -> Unit)? = null

    fun asked(report: () -> Unit) {
        this.report = report
    }

    fun resumed() {
        report?.also { report = null }?.invoke()
    }
}

/**
 * Draws in-app messages built in the console over your activities: cards, banners, sheets, full screen, carousels,
 * tappable pictures and your own custom messages. Works with Views and Jetpack Compose alike.
 */
object FtEngageInApp {
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private var current: WeakReference<Activity>? = null
    private var overlay: WeakReference<View>? = null
    private var overlayFor: String? = null
    private var stop: (() -> Unit)? = null
    private val custom = HashMap<String, Pair<InAppEngine, InAppMessage>>()
    private val permission = PermissionAnswer()

    /** The look used at night when you did not set one: dark surfaces with light text. */
    val DARK = InAppStyle(accent = Color.rgb(140, 140, 255), background = Color.rgb(24, 26, 31), text = Color.rgb(240, 241, 245))

    /**
     * Starts drawing messages for [engage]. Call once, in `Application.onCreate`, after `FtEngageAndroid.start`.
     *
     * [onAction] is told about every button, tapped picture area and link in a message, as an [EngageAction]; return
     * true when you handled it. Open your own screens and chat from here. Without it, links open in the browser or
     * the app that owns them, and the SDK closes, copies, pages and tracks by itself; [EngageAction.OpenScreen] and
     * [EngageAction.OpenChat] do nothing until you handle them.
     *
     * [onCustom] draws messages whose layout is custom: it gets the payload from the console (plus `messageId`).
     * Report what the person did with [customClicked] and [customDismissed]. Without it, the plain card is drawn.
     *
     * [darkStyle] is used when the phone is in dark mode; without one, the default dark look is used if [style] is the
     * default, and [style] itself otherwise.
     */
    fun attach(
        engage: FtEngage,
        application: Application,
        style: InAppStyle = InAppStyle(),
        darkStyle: InAppStyle? = null,
        onAction: ((EngageAction) -> Boolean)? = null,
        onCustom: ((Map<String, Any?>) -> Unit)? = null,
    ) = start(engage, application, null, style, darkStyle, onAction, onCustom)

    /**
     * As [attach] above, saying what messages that match your app cannot read from your theme. [design] applies to
     * messages set to match your app in the console; [EngageSlotView] takes its own.
     */
    fun attach(
        engage: FtEngage,
        application: Application,
        design: EngageDesign?,
        style: InAppStyle = InAppStyle(),
        darkStyle: InAppStyle? = null,
        onAction: ((EngageAction) -> Boolean)? = null,
        onCustom: ((Map<String, Any?>) -> Unit)? = null,
    ) = start(engage, application, design, style, darkStyle, onAction, onCustom)

    private fun start(
        engage: FtEngage,
        application: Application,
        design: EngageDesign?,
        style: InAppStyle,
        darkStyle: InAppStyle?,
        onAction: ((EngageAction) -> Boolean)?,
        onCustom: ((Map<String, Any?>) -> Unit)?,
    ) {
        val engine = engage.inApp ?: return
        stop?.invoke()
        val answered = { context: Context -> work.execute { engage.setPush(FtEngagePush.status(context)) } }
        val controls = InAppControls(engine, { name, props -> engage.track(name, props) }, style, darkStyle ?: if (style == InAppStyle()) DARK else style, onAction, onCustom, design) { activity ->
            val context = activity.applicationContext
            permission.asked { answered(context) }
        }
        engage.drawsInApp()
        engage.buildKind = if (application.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) "debug" else "release"
        val report = Runnable {
            val activity = current?.get() ?: return@Runnable
            val look = runCatching { EngageTheme.appLook(activity, controls.design, controls.style, controls.dark) }.getOrNull() ?: return@Runnable
            work.execute { engage.reportAppLook(look) }
        }
        val drawing = engine.subscribe { message -> main.post { current?.get()?.let { present(it, message, controls) } } }
        val withdrawing = engine.onWithdraw { message -> main.post { withdraw(message.id) } }
        stop = { drawing(); withdrawing() }
        application.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityResumed(a: Activity) {
                current = WeakReference(a)
                permission.resumed()
                work.execute { engine.refresh() }
                main.removeCallbacks(report)
                main.postDelayed(report, 2_000)
            }
            override fun onActivityPaused(a: Activity) {}
            override fun onActivityCreated(a: Activity, b: Bundle?) {}
            override fun onActivityStarted(a: Activity) {}
            override fun onActivityStopped(a: Activity) {}
            override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: Activity) {}
        })
        work.execute { engine.refresh(force = true) }
    }

    /** Tell the SDK the person tapped your custom message, so it is counted and the message counts as closed. */
    fun customClicked(messageId: String) {
        custom.remove(messageId)?.let { (engine, m) -> engine.clicked(m) }
    }

    /** Tell the SDK the person closed your custom message without acting on it. */
    fun customDismissed(messageId: String) {
        custom.remove(messageId)?.let { (engine, m) -> engine.dismissed(m) }
    }

    private fun night(activity: Activity) = activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

    private fun look(activity: Activity, d: InAppDesign, style: InAppStyle, dark: InAppStyle): Look {
        val base = if (night(activity)) dark else style
        val s = d.style
        val density = activity.resources.displayMetrics.density
        return Look(
            s.background ?: base.background, s.text ?: base.text, s.accent ?: base.accent, s.buttonText ?: Color.WHITE,
            (s.radius?.toFloat() ?: base.radiusDp) * density, s.overlay ?: 0.45f, s.dismissOnTapOutside, s.closeButton, s.animation, density,
        )
    }

    /** The plain card, as a design, so one drawing path serves old and new messages. */
    private fun plainDesign(m: InAppMessage): InAppDesign {
        val blocks = m.parts.mapNotNull { part ->
            when (part) {
                InAppPart.IMAGE -> m.imageUrl?.let { DesignBlock.Image(it, null, "wide", emptyList()) }
                InAppPart.TITLE -> DesignBlock.Heading(m.title)
                InAppPart.BODY -> DesignBlock.Body(m.body)
                InAppPart.BUTTON -> m.buttonLabel?.let { DesignBlock.Button(it, "primary", plainActions(m.actionUrl).ifEmpty { listOf(EngageAction.Close) }) }
            }
        }
        return InAppDesign(if (m.layout == InAppLayout.BANNER) "banner" else "modal", m.position, listOf(blocks), null, DesignStyle())
    }

    private fun reduceMotion(activity: Activity): Boolean =
        runCatching { Settings.Global.getFloat(activity.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }.getOrDefault(false)

    internal fun open(activity: Activity, url: String) {
        runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    }

    internal fun askForNotifications(activity: Activity) {
        runCatching {
            if (android.os.Build.VERSION.SDK_INT >= 33) {
                activity.requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 7821)
            } else {
                activity.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
            }
        }
    }

    private fun animateIn(activity: Activity, view: View, look: Look, layout: String, position: InAppPosition) {
        if (reduceMotion(activity)) return
        when (look.animation) {
            "none" -> return
            "fade" -> { view.alpha = 0f; view.animate().alpha(1f).setDuration(200).start() }
            "slide" -> {
                val from = look.dp(if (layout == "sheet" || position == InAppPosition.BOTTOM) 56f else if (position == InAppPosition.TOP) -56f else 28f).toFloat()
                view.alpha = 0f
                view.translationY = from
                view.animate().alpha(1f).translationY(0f).setDuration(280).setInterpolator(DecelerateInterpolator()).start()
            }
            "pop" -> {
                view.alpha = 0f
                view.scaleX = 0.92f
                view.scaleY = 0.92f
                view.animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(240).setInterpolator(OvershootInterpolator(1.2f)).start()
            }
            else -> { view.alpha = 0f; view.translationY = look.dp(8f).toFloat(); view.animate().alpha(1f).translationY(0f).setDuration(220).start() }
        }
    }

    /** Takes a message down without counting it as closed: the person reached a marked screen. */
    internal fun withdraw(id: String) {
        if (overlayFor != id) return
        overlayFor = null
        overlay?.get()?.let { (it.parent as? ViewGroup)?.removeView(it) }
    }

    /** Draws [m] over [activity]. Returns the overlay (so tests can look at it), or null when nothing is drawn. */
    internal fun present(activity: Activity, m: InAppMessage, c: InAppControls): View? {
        val root = activity.window?.decorView as? ViewGroup ?: return null
        overlay?.get()?.let { (it.parent as? ViewGroup)?.removeView(it) }
        var design = m.design ?: plainDesign(m)
        if (design.layout == "custom") {
            val handler = c.onCustom
            val payload = design.custom
            if (handler != null && payload != null) {
                custom[m.id] = c.engine to m
                c.engine.shown(m)
                handler(payload + ("messageId" to m.id) + listOfNotNull(design.size?.let { "engageSize" to it }))
                return null
            }
            if (design.pages.isEmpty()) design = plainDesign(m)
        }
        if (design.adapt == 1 && design.pages.isNotEmpty()) return presentAdaptive(activity, root, m, design, c)
        val look = look(activity, design, c.style, c.dark)
        val layout = if (design.layout == "custom") "modal" else design.layout
        val position = design.position ?: when (layout) { "sheet" -> InAppPosition.BOTTOM; "banner" -> InAppPosition.TOP; else -> InAppPosition.CENTER }
        var tapped = false
        var done = false
        var pager: Pager? = null
        var layer: FrameLayout? = null

        fun leave() {
            if (done) return
            done = true
            layer?.let { (it.parent as? ViewGroup)?.removeView(it) }
            if (tapped) c.engine.finished(m) else c.engine.dismissed(m)
        }

        val host = ActionHost(
            handler = c.onAction,
            open = { open(activity, it) },
            page = { pager?.go(it) },
            copy = { copyToClipboard(activity, it) },
            track = { c.track(it, mapOf("message" to m.id)) },
            pushPermission = {
                c.onAskPermission(activity)
                askForNotifications(activity)
            },
        )
        val onButton = { actions: List<EngageAction>, _: String? ->
            if (!tapped && !dismissOnly(actions)) {
                tapped = true
                c.engine.tapped(m)
            }
            if (runActions(actions, host) == Outcome.CLOSE) leave()
        }
        val bare = layout == "image"
        val full = layout == "fullscreen"
        val sized = design.size?.on(activity, layout)
        val holder = savedCard(activity, design, look, m.title, inline = false, onButton, { event, value -> c.track(event, mapOf("message" to m.id, "value" to value)) }, ::leave, sized).also { pager = it.second }.first
        sized?.let { showPictures(holder, it.fit, it.aspect) }
        val tall = sized?.height?.let { look.dp(it.toFloat()) } ?: ViewGroup.LayoutParams.WRAP_CONTENT
        val shell = FrameLayout(activity)
        when {
            full -> {
                shell.setBackgroundColor(look.background)
                shell.isClickable = true
                val scroll = ScrollView(activity).apply { isFillViewport = true; setPadding(look.dp(8f), look.dp(48f), look.dp(8f), look.dp(24f)) }
                val column = sized?.width?.let { look.dp(it.toFloat()) } ?: ViewGroup.LayoutParams.MATCH_PARENT
                scroll.addView(holder, FrameLayout.LayoutParams(column, tall, Gravity.CENTER))
                shell.addView(scroll, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            }
            layout == "banner" -> {
                shell.setPadding(look.dp(12f), look.dp(40f), look.dp(12f), look.dp(24f))
                val wide = sized?.width?.let { look.dp(it.toFloat()) } ?: ViewGroup.LayoutParams.MATCH_PARENT
                sized?.let { val gap = look.dp(it.margin.toFloat()); shell.setPadding(gap, look.dp(40f), gap, look.dp(24f)) }
                shell.addView(holder, FrameLayout.LayoutParams(wide, tall, Gravity.CENTER_HORIZONTAL))
            }
            else -> {
                shell.setBackgroundColor(Color.argb((look.overlay * 255).toInt(), 0, 0, 0))
                shell.isClickable = true
                if (look.dismissOnTapOutside != false) shell.setOnClickListener { leave() }
                val sheet = layout == "sheet"
                shell.setPadding(if (sheet) 0 else look.dp(16f), look.dp(40f), if (sheet) 0 else look.dp(16f), if (sheet) 0 else look.dp(24f))
                val usual = if (sheet) ViewGroup.LayoutParams.MATCH_PARENT else look.dp(420f).coerceAtMost(activity.resources.displayMetrics.widthPixels - look.dp(32f))
                val width = sized?.width?.let { look.dp(it.toFloat()) } ?: usual
                if (sized != null && !sheet) {
                    val edges = safeEdges(activity)
                    val gap = look.dp(sized.margin.toFloat())
                    shell.setPadding(maxOf(gap, edges[0]), maxOf(gap, edges[1]), maxOf(gap, edges[2]), maxOf(gap, edges[3]))
                }
                val gravity = (if (sheet) Gravity.BOTTOM else when (position) { InAppPosition.TOP -> Gravity.TOP; InAppPosition.CENTER -> Gravity.CENTER_VERTICAL; InAppPosition.BOTTOM -> Gravity.BOTTOM }) or Gravity.CENTER_HORIZONTAL
                val placed = if (sheet) gravity else gravityFor(sized?.position, gravity and Gravity.VERTICAL_GRAVITY_MASK) or Gravity.CENTER_HORIZONTAL
                shell.addView(holder, FrameLayout.LayoutParams(width, tall, placed))
            }
        }
        layer = shell
        val params = if (layout == "banner") {
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, if (position == InAppPosition.BOTTOM) Gravity.BOTTOM else Gravity.TOP)
        } else {
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        root.addView(shell, params)
        shell.engageSensitive = true
        overlay = WeakReference(shell)
        overlayFor = m.id
        animateIn(activity, holder, look, layout, position)
        c.engine.shown(m)
        return shell
    }

    /**
     * A design saved without `adapt`: its pages in its card, with the close button. [inline] is a card in a slot, inside
     * the app's own screen: outlined, with no shadow. The pager is given back for the page actions.
     */
    private fun savedCard(
        activity: Activity, design: InAppDesign, look: Look, title: String, inline: Boolean,
        onButton: (List<EngageAction>, String?) -> Unit, onRate: (String, Int) -> Unit, onClose: () -> Unit,
        sized: FrameSize? = null,
    ): Pair<FrameLayout, Pager?> {
        val layout = if (design.layout == "custom") "modal" else design.layout
        val blocks = BlockViews(activity, look, onButton, onRate)
        val pageViews = design.pages.mapIndexed { p, page ->
            LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                page.forEachIndexed { i, b ->
                    val own = design.blockLayout(p, i)
                    blocks.view(b, own.font)?.let { made ->
                        val view = sized(activity, made, b, own.box, own.align ?: if (layout == "banner") "start" else "center")
                        gapAbove(activity, own.box)?.let { gap -> ((view.layoutParams as? LinearLayout.LayoutParams) ?: LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).also { view.layoutParams = it }).topMargin = look.dp(gap.toFloat()) }
                        addView(view)
                    }
                }
            }
        }
        var pager: Pager? = null
        val content: View = if (pageViews.size > 1) Pager(activity, look, pageViews).also { pager = it } else pageViews.first()

        val bare = layout == "image"
        val full = layout == "fullscreen"
        val corner = sized?.radius?.let { look.dp(it.toFloat()).toFloat() } ?: look.radiusPx
        val card = FrameLayout(activity).apply {
            val pad = sized?.padding?.let { look.dp(it.toFloat()) } ?: if (bare) 0 else look.dp(20f)
            val head = if (sized != null && !bare && look.closeButton != false) maxOf(pad, look.dp(48f)) else pad
            setPadding(pad, head, pad, pad)
            background = when {
                bare || full -> null
                layout == "sheet" -> GradientDrawable().apply { setColor(look.background); val r = corner; cornerRadii = floatArrayOf(r, r, r, r, 0f, 0f, 0f, 0f) }
                else -> GradientDrawable().apply { setColor(look.background); cornerRadius = corner }
            }
            if (inline) {
                val line = if (night(activity)) Color.argb(46, 242, 243, 245) else Color.argb(41, 20, 22, 28)
                (background as? GradientDrawable)?.setStroke(maxOf(1, look.density.toInt()), line)
                clipToOutline = true
            } else {
                elevation = if (full) 0f else look.dp(12f).toFloat()
                if (android.os.Build.VERSION.SDK_INT >= 28) accessibilityPaneTitle = title
            }
            isClickable = true
            val body = if (sized == null || full) content else ScrollView(activity).apply {
                isVerticalScrollBarEnabled = false
                addView(content, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
            }
            addView(body, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        }
        val closeButton = TextView(activity).apply {
            text = "×"
            contentDescription = "Close"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
            setTextColor(if (bare) Color.WHITE else look.text)
            alpha = 0.7f
            typeface = Typeface.DEFAULT
            gravity = Gravity.CENTER
            minWidth = look.dp(48f)
            minHeight = look.dp(48f)
            isClickable = true
            isFocusable = true
            elevation = look.dp(13f).toFloat()
            setOnClickListener { onClose() }
        }
        val holder = FrameLayout(activity).apply {
            addView(card, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, if (full || sized?.height != null) ViewGroup.LayoutParams.MATCH_PARENT else ViewGroup.LayoutParams.WRAP_CONTENT))
            if (look.closeButton != false) addView(closeButton, FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.END or Gravity.TOP))
        }
        return holder to pager
    }

    /** The card of a design saved without `adapt`, for a slot. */
    internal fun slotCard(
        activity: Activity, design: InAppDesign, style: InAppStyle, dark: InAppStyle, title: String,
        onButton: (List<EngageAction>, String?) -> Unit, onRate: (String, Int) -> Unit, onClose: () -> Unit,
    ) = savedCard(activity, design, look(activity, design, style, dark), title, inline = true, onButton, onRate, onClose)

    private fun presentAdaptive(activity: Activity, root: ViewGroup, m: InAppMessage, design: InAppDesign, c: InAppControls): View {
        var tapped = false
        var done = false
        var layer: View? = null

        fun leave() {
            if (done) return
            done = true
            layer?.let { (it.parent as? ViewGroup)?.removeView(it) }
            if (tapped) c.engine.finished(m) else c.engine.dismissed(m)
        }

        var card: AdaptiveCard? = null
        val host = ActionHost(
            handler = c.onAction,
            open = { open(activity, it) },
            page = { card?.go(it) },
            copy = { copyToClipboard(activity, it) },
            track = { c.track(it, mapOf("message" to m.id)) },
            pushPermission = {
                c.onAskPermission(activity)
                askForNotifications(activity)
            },
        )
        val shell = AdaptiveShell(activity) { shell ->
            val look = resolveLook(design, EngageTheme.environment(activity, c.design, c.style, c.dark))!!
            val made = AdaptiveCard(
                activity, design, look, m.title, inline = false,
                onButton = { actions, _ ->
                    if (!tapped && !dismissOnly(actions)) {
                        tapped = true
                        c.engine.tapped(m)
                    }
                    if (runActions(actions, host) == Outcome.CLOSE) leave()
                },
                onRate = { event, value -> c.track(event, mapOf("message" to m.id, "value" to value)) },
                onClose = ::leave,
            )
            card = made
            shell.place(made, design, ::leave)
        }
        layer = shell
        val drawn = card!!
        val banner = drawn.look.frame.presentation == "banner"
        val params = if (banner) {
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, if (drawn.look.frame.place.startsWith("bottom")) Gravity.BOTTOM else Gravity.TOP)
        } else {
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        root.addView(shell, params)
        shell.engageSensitive = true
        overlay = WeakReference(shell)
        overlayFor = m.id
        val density = activity.resources.displayMetrics.density
        val motion = Look(0, 0, 0, 0, 0f, 0f, null, null, drawn.look.motion, density)
        animateIn(activity, drawn, motion, design.layout, design.position ?: InAppPosition.CENTER)
        c.engine.shown(m)
        return shell
    }
}
