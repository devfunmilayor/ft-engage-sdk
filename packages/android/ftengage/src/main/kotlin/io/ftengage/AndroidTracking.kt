package io.ftengage

import android.app.Activity
import android.app.AlertDialog
import android.app.Application
import android.content.Context
import android.graphics.Color
import android.graphics.Rect
import android.text.method.PasswordTransformationMethod
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.widget.AbsListView
import android.widget.Button
import android.widget.CompoundButton
import android.widget.EditText
import android.widget.ImageView
import android.widget.TextView
import java.lang.ref.WeakReference
import java.util.Collections
import java.util.WeakHashMap

private const val SENSITIVE_TAG = "engage-sensitive"
private val errorWords = Regex("\\b(error|failed|invalid|unable|wrong|declined|insufficient|try again|not found|denied|expired|incorrect|required|could not|cannot)\\b", RegexOption.IGNORE_CASE)

/** Keeps this view and everything inside it out of FT.Engage screen reading. */
var View.engageSensitive: Boolean
    get() = tag == SENSITIVE_TAG || contentDescription?.toString() == SENSITIVE_TAG
    set(value) {
        tag = if (value) SENSITIVE_TAG else null
    }

private val conversations: MutableSet<View> = Collections.newSetFromMap(WeakHashMap())

/**
 * Set by the messenger on itself: nothing inside is read as screen text and a tap there carries no words.
 * Unlike [engageSensitive] it changes nothing about replay pictures.
 */
var View.engageConversation: Boolean
    get() = this in conversations
    set(value) {
        if (value) conversations.add(this) else conversations.remove(this)
    }

class SharedPreferencesStorage(context: Context) : EngageStorage {
    private val prefs = context.getSharedPreferences("ft_engage", Context.MODE_PRIVATE)
    override fun get(key: String): String? = prefs.getString(key, null)
    override fun set(key: String, value: String?) {
        prefs.edit().apply { if (value == null) remove(key) else putString(key, value) }.commit()
    }
}

private fun isList(view: View) = view is AbsListView || view.javaClass.name.endsWith("RecyclerView")

/** Reads what is on an activity's screen in words. Field values are never read; with [strict], the words of list rows are not either. */
fun readScreen(activity: Activity, strict: Boolean = false): ScreenContent {
    val root = activity.window?.decorView ?: return ScreenContent()
    if (root.engageConversation) return ScreenContent()
    val texts = mutableListOf<String>()
    val buttons = mutableListOf<String>()
    val fields = mutableListOf<ScreenField>()
    val errors = mutableListOf<ScreenError>()
    var images = 0
    var items = 0
    val screen = Rect()
    root.getGlobalVisibleRect(screen)
    fun visit(view: View, inRow: Boolean) {
        if (view.visibility != View.VISIBLE || view.alpha < 0.01f || view.engageSensitive || view.engageConversation) return
        val rect = Rect()
        if (!view.getGlobalVisibleRect(rect) || !Rect.intersects(rect, screen)) return
        when (view) {
            is EditText -> {
                val label = view.hint?.toString() ?: view.contentDescription?.toString() ?: "Field"
                val error = view.error?.toString()
                fields += ScreenField(label, !view.text.isNullOrEmpty(), error)
                if (error != null) errors += ScreenError("field", error, label)
                return
            }
            is Button, is CompoundButton -> {
                if (!inRow) (view.text?.toString()?.takeIf { it.isNotBlank() } ?: view.contentDescription?.toString())?.let { buttons += it }
                return
            }
            is TextView -> view.text?.toString()?.takeIf { !inRow && it.isNotBlank() }?.let {
                if (view.isClickable) buttons += it else texts += it
                val red = view.currentTextColor
                if (Color.red(red) > 180 && Color.green(red) < 90 && Color.blue(red) < 90 && errorWords.containsMatchIn(it)) errors += ScreenError("inline", it)
            }
            is ImageView -> images += 1
        }
        val list = isList(view)
        if (list) items += (view as ViewGroup).childCount
        if (view is ViewGroup) for (i in 0 until view.childCount) visit(view.getChildAt(i), inRow || (strict && list))
    }
    visit(root, false)
    return ScreenContent(title = activity.title?.toString(), texts = texts, buttons = buttons, fields = fields, errors = errors, images = images, listItems = items)
}

/** Reads an alert dialog that is showing, as a dialog and, when it reads like one, an error. */
fun readDialog(dialog: AlertDialog): ScreenContent {
    val title = dialog.findViewById<TextView>(android.R.id.title)?.text?.toString()
    val message = dialog.findViewById<TextView>(android.R.id.message)?.text?.toString()
    val all = listOfNotNull(title, message).joinToString(" ")
    return ScreenContent(dialog = title ?: message, texts = listOfNotNull(message), errors = if (errorWords.containsMatchIn(all)) listOf(ScreenError("dialog", all)) else emptyList())
}

private class TouchCallback(private val inner: Window.Callback, private val engage: FtEngage, private val window: WeakReference<Window>) : Window.Callback by inner {
    private var downX = 0f
    private var downY = 0f
    private var downAt = 0L

    private fun moved(event: MotionEvent) {
        val root = window.get()?.decorView ?: return
        val width = engage.config.frames?.width ?: return
        if (root.width <= 0) return
        fun frame(v: Float) = (v * width / root.width).toInt()
        val swiped = Math.hypot((event.rawX - downX).toDouble(), (event.rawY - downY).toDouble()) > 24 * root.resources.displayMetrics.density
        if (swiped && (within(root, downX, downY) || within(root, event.rawX, event.rawY))) return
        if (swiped) engage.touched(frame(downX), frame(downY), frame(event.rawX), frame(event.rawY), event.eventTime - downAt)
        else engage.touched(frame(event.rawX), frame(event.rawY), dead = find(root, event.rawX.toInt(), event.rawY.toInt()) == null)
    }

    /** A touch position in window pixels, from screen pixels. */
    private fun inWindow(root: View, rawX: Float, rawY: Float): Pair<Int, Int> {
        val screen = IntArray(2)
        val window = IntArray(2)
        root.getLocationOnScreen(screen)
        root.getLocationInWindow(window)
        return (rawX.toInt() - screen[0] + window[0]) to (rawY.toInt() - screen[1] + window[1])
    }

    private fun within(root: View, rawX: Float, rawY: Float): Boolean {
        val (x, y) = inWindow(root, rawX, rawY)
        return secureZone(root, x, y, null)?.contains(x, y) == true
    }

    /** Records a touch where a secret is entered as the area only. True when it was one. */
    private fun zoned(root: View, event: MotionEvent): Boolean {
        val (x, y) = inWindow(root, event.rawX, event.rawY)
        val hit = find(root, event.rawX.toInt(), event.rawY.toInt())
        val zone = secureZone(root, x, y, (hit as? TextView)?.text?.toString()) ?: return false
        val scale = (engage.config.frames?.width ?: root.width).toFloat() / root.width
        engage.zoneTap((zone.left * scale).toInt(), (zone.top * scale).toInt(), (zone.width() * scale).toInt(), (zone.height() * scale).toInt())
        return true
    }

    override fun dispatchTouchEvent(event: MotionEvent?): Boolean {
        if (event?.actionMasked == MotionEvent.ACTION_DOWN) {
            downX = event.rawX
            downY = event.rawY
            downAt = event.eventTime
        }
        if (event?.actionMasked == MotionEvent.ACTION_UP) {
            val root = window.get()?.decorView
            if (root != null && root.width > 0 && root.height > 0) {
                val swiped = Math.hypot((event.rawX - downX).toDouble(), (event.rawY - downY).toDouble()) > 24 * root.resources.displayMetrics.density
                if (swiped) {
                    runCatching { moved(event) }
                } else if (!runCatching { zoned(root, event) }.getOrDefault(true)) {
                    runCatching { moved(event) }
                    val hit = find(root, event.rawX.toInt(), event.rawY.toInt())
                    val label = tapLabel(hit)
                    engage.pixelDensity = root.resources.displayMetrics.density.toDouble()
                    engage.tap(event.rawX.toDouble() / root.width, event.rawY.toDouble() / root.height, label, dead = hit == null, vw = root.width, vh = root.height)
                }
            }
        }
        return inner.dispatchTouchEvent(event)
    }

    private fun find(view: View, x: Int, y: Int): View? {
        if (view.visibility != View.VISIBLE) return null
        val r = Rect()
        if (!view.getGlobalVisibleRect(r) || !r.contains(x, y)) return null
        if (view is ViewGroup) for (i in view.childCount - 1 downTo 0) find(view.getChildAt(i), x, y)?.let { return it }
        return if (view.isClickable || view.isLongClickable) view else null
    }
}

/** The words a tap may report. Never what was typed, and never anything from a list row, which is customer data. */
internal fun tapLabel(hit: View?): String? {
    if (hit == null || hit is EditText) return null
    var parent: Any? = hit
    while (parent is View) {
        if (isList(parent) || parent.engageConversation) return null
        parent = parent.parent
    }
    return (hit as? TextView)?.text?.toString() ?: hit.contentDescription?.toString()
}

/** Turns on automatic tracking for an Android app: screens, what is on them, taps, crashes and deep links. */
object FtEngageAndroid {
    private var current: WeakReference<Activity>? = null
    private val handler = Handler(Looper.getMainLooper())

    fun start(application: Application, config: EngageConfig, readEveryMs: Long = 1500): FtEngage {
        val engage = FtEngage(config.copy(appPackage = config.appPackage ?: application.packageName), SharedPreferencesStorage(application))
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            runCatching { engage.recordCrash(error) }
            previous?.uncaughtException(thread, error)
        }
        engage.integrityChecks = { AndroidIntegrity.checks(application, config.signatureSha256) }
        config.playCloudProjectNumber?.let { engage.integrityToken = PlayIntegrity.provider(application, it) }
        if (config.integrity) Thread({ runCatching { engage.checkIntegrity() } }, "ft-engage-integrity").apply { isDaemon = true }.start()
        if (engage.needsInstallSource) PlayInstallReferrer.read(application) { engage.reportInstallSource(it) }
        val connectivity = application.getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as? android.net.ConnectivityManager
        engage.onUnmeteredNetwork = {
            runCatching {
                connectivity?.getNetworkCapabilities(connectivity.activeNetwork)
                    ?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true
            }.getOrDefault(false)
        }
        val reader = object : Runnable {
            override fun run() {
                current?.get()?.let { activity ->
                    when (val change = runCatching { engage.content(readScreen(activity, engage.strictMasking)) }.getOrNull()) {
                        is ContentChange.Error -> frame(engage, activity, FrameReason.ERROR, change.message)
                        ContentChange.Changed -> frame(engage, activity, FrameReason.CHANGE)
                        else -> Unit
                    }
                }
                handler.postDelayed(this, readEveryMs)
            }
        }
        handler.postDelayed(reader, readEveryMs)
        var started = 0
        application.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityCreated(a: Activity, b: Bundle?) {
                a.intent?.data?.let { engage.openedFrom(it.toString()) }
                a.window?.let { w -> if (w.callback !is TouchCallback) w.callback = TouchCallback(w.callback, engage, WeakReference(w)) }
            }
            override fun onActivityStarted(a: Activity) { started += 1 }
            override fun onActivityResumed(a: Activity) {
                current = WeakReference(a)
                engage.screen(a.javaClass.simpleName)
                engage.mark("fg")
                handler.postDelayed({ if (current?.get() === a) frame(engage, a, FrameReason.SCREEN) }, 350)
            }
            override fun onActivityPaused(a: Activity) {}
            override fun onActivityStopped(a: Activity) {
                started -= 1
                if (started <= 0) {
                    engage.mark("bg")
                    engage.flush(force = true)
                }
            }
            override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: Activity) {}
        })
        return engage
    }

    /** Takes and records a masked frame of [activity] when replay is on. */
    fun frame(engage: FtEngage, activity: Activity, why: FrameReason, error: String? = null) {
        val config = engage.config.frames ?: return
        if (!engage.recordingFrames) return
        FrameCapture.take(activity, config, engage.showAmounts) { shot -> shot?.let { engage.frameTaken(it, why, error) } }
    }

    /** Call from `onNewIntent` when an already open activity receives a link. */
    fun opened(engage: FtEngage, activity: Activity) {
        activity.intent?.data?.let { engage.openedFrom(it.toString()) }
    }
}
