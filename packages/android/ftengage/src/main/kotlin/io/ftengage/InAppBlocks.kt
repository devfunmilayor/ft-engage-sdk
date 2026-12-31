package io.ftengage

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/** The colours and shape a message is drawn with after its own style is laid over the app's. */
internal class Look(
    val background: Int,
    val text: Int,
    val accent: Int,
    val buttonText: Int,
    val radiusPx: Float,
    val overlay: Float,
    val dismissOnTapOutside: Boolean?,
    val closeButton: Boolean?,
    val animation: String?,
    val density: Float,
) {
    fun dp(v: Float) = (v * density).toInt()
}

private val main = Handler(Looper.getMainLooper())
private val images = Executors.newFixedThreadPool(2) { r -> Thread(r, "ft-engage-inapp-images").apply { isDaemon = true } }

/** A picture with a fixed shape, rounded corners and, once loaded, hot areas the person can tap. */
internal class AspectImage(private val activity: Activity, private val look: Look, block: DesignBlock.Image, private val onTap: (List<EngageAction>, String?) -> Unit) : FrameLayout(activity) {
    private val picture = ImageView(activity)
    private val ratio = when (block.aspect) { "square" -> 1f; "tall" -> 4f / 3f; else -> 9f / 16f }
    private val fit = block.aspect == "fit"
    private var loadedRatio: Float? = null
    private var chosenRatio: Float? = null
    private var fixedHeight: Int? = null
    private val spots = block.hotspots

    init {
        picture.scaleType = if (fit) ImageView.ScaleType.FIT_CENTER else ImageView.ScaleType.CENTER_CROP
        picture.contentDescription = block.alt
        picture.importantForAccessibility = if (block.alt == null) View.IMPORTANT_FOR_ACCESSIBILITY_NO else View.IMPORTANT_FOR_ACCESSIBILITY_YES
        addView(picture, LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(view: View, outline: Outline) = outline.setRoundRect(0, 0, view.width, view.height, look.dp(10f).toFloat())
        }
        clipToOutline = true
        visibility = View.INVISIBLE
        for (h in spots) addView(spot(h))
        images.execute {
            val bitmap = InAppImages.load(activity.applicationContext, block.url)
            main.post {
                if (bitmap == null) {
                    visibility = View.GONE
                } else {
                    loadedRatio = bitmap.height.toFloat() / bitmap.width
                    picture.setImageBitmap(bitmap)
                    visibility = View.VISIBLE
                    requestLayout()
                }
            }
        }
    }

    private fun spot(h: Hotspot): View = TextView(activity).apply {
        contentDescription = h.label ?: "Open"
        isClickable = true
        isFocusable = true
        if (h.label != null) {
            text = h.label
            gravity = Gravity.CENTER
            setTextColor(look.buttonText)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.DEFAULT_BOLD
            background = GradientDrawable().apply { setColor((look.accent and 0x00FFFFFF) or 0xCC000000.toInt()); cornerRadius = look.dp(10f).toFloat() }
        }
        setOnClickListener { onTap(h.actions, h.label) }
    }

    fun choose(scale: ImageView.ScaleType?, heightOverWidth: Float?) {
        scale?.let { picture.scaleType = it }
        chosenRatio = heightOverWidth
        requestLayout()
    }

    /** The height and fit chosen for this block alone. */
    fun fix(height: Int?, scale: ImageView.ScaleType?) {
        fixedHeight = height
        scale?.let { picture.scaleType = it }
    }

    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val w = MeasureSpec.getSize(widthSpec)
        val r = chosenRatio ?: if (fit) (loadedRatio ?: ratio) else ratio
        val h = fixedHeight ?: (w * r).roundToInt()
        super.onMeasure(MeasureSpec.makeMeasureSpec(w, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        val w = r - l
        val h = b - t
        spots.forEachIndexed { i, s ->
            val v = getChildAt(i + 1) ?: return@forEachIndexed
            val x = (s.x * w).toInt()
            val y = (s.y * h).toInt()
            val right = (x + s.w * w).toInt().coerceAtMost(w)
            val bottom = (y + s.h * h).toInt().coerceAtMost(h)
            v.measure(MeasureSpec.makeMeasureSpec(right - x, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(bottom - y, MeasureSpec.EXACTLY))
            v.layout(x, y, right, bottom)
        }
    }
}

/** A row of pages that snaps to one page at a time, with dots underneath. */
internal class Pager(private val activity: Activity, private val look: Look, private val pages: List<View>) : LinearLayout(activity) {
    private val scroller = HorizontalScrollView(activity)
    private val row = LinearLayout(activity)
    private val dots = LinearLayout(activity)
    var index = 0
        private set
    private var from = 0

    init {
        orientation = VERTICAL
        scroller.isHorizontalScrollBarEnabled = false
        scroller.overScrollMode = OVER_SCROLL_NEVER
        row.orientation = HORIZONTAL
        for (p in pages) row.addView(p, LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT))
        scroller.addView(row, FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        addView(scroller, LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        dots.gravity = Gravity.CENTER
        dots.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        repeat(pages.size) { dots.addView(View(activity)) }
        addView(dots, LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, look.dp(24f)))
        paintDots()
        scroller.setOnTouchListener { _, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> from = index
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> scroller.post { settle() }
            }
            false
        }
    }

    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val w = MeasureSpec.getSize(widthSpec)
        for (p in pages) (p.layoutParams as LayoutParams).width = w
        super.onMeasure(widthSpec, heightSpec)
    }

    private fun settle() {
        val w = scroller.width.takeIf { it > 0 } ?: return
        val moved = scroller.scrollX - from * w
        val target = when {
            moved > w * 0.2f -> from + 1
            moved < -w * 0.2f -> from - 1
            else -> from
        }
        go(target.coerceIn(0, pages.size - 1))
    }

    fun go(page: Int) {
        val n = page.coerceIn(0, pages.size - 1)
        val w = scroller.width
        if (w > 0) scroller.smoothScrollTo(n * w, 0)
        if (n != index) {
            index = n
            paintDots()
            announceForAccessibility("Page ${n + 1} of ${pages.size}")
        }
    }

    private fun paintDots() {
        for (i in 0 until dots.childCount) {
            val dot = dots.getChildAt(i)
            val size = look.dp(if (i == index) 8f else 6f)
            dot.layoutParams = LayoutParams(size, size).apply { setMargins(look.dp(3f), 0, look.dp(3f), 0) }
            dot.background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(if (i == index) look.accent else (look.text and 0x00FFFFFF) or 0x40000000) }
        }
    }
}

/** Builds the views for blocks, wiring taps to the message. */
internal class BlockViews(
    private val activity: Activity,
    private val look: Look,
    private val onButton: (List<EngageAction>, String?) -> Unit,
    private val onRate: (event: String, value: Int) -> Unit,
) {
    private fun text(t: String, sp: Float, bold: Boolean, alpha: Float = 1f) = TextView(activity).apply {
        this.text = t
        setTextColor(look.text)
        this.alpha = alpha
        setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
        if (bold) typeface = Typeface.DEFAULT_BOLD
        setPadding(0, 0, 0, look.dp(8f))
    }

    private fun filled(color: Int, radius: Float, stroke: Int? = null) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = radius
        stroke?.let { setStroke(look.dp(1.5f), it) }
    }

    fun view(b: DesignBlock, font: InAppFont? = null): View? = when (b) {
        is DesignBlock.Heading -> text(b.text, 20f, true).apply {
            isFocusable = true
            setPadding(0, 0, look.dp(28f), look.dp(6f))
            if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
            setInAppFont(font)
        }
        is DesignBlock.Body -> text(b.text, 15f, false, 0.85f).apply { setPadding(0, 0, 0, look.dp(12f)); setInAppFont(font) }
        is DesignBlock.Image -> AspectImage(activity, look, b, onButton).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { bottomMargin = look.dp(12f) }
        }
        is DesignBlock.Button -> TextView(activity).apply {
            text = b.label
            isClickable = true
            isFocusable = true
            gravity = Gravity.CENTER
            minHeight = look.dp(48f)
            setPadding(look.dp(16f), 0, look.dp(16f), 0)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            typeface = Typeface.DEFAULT_BOLD
            when (b.style) {
                "secondary" -> { setTextColor(look.accent); background = filled(Color.TRANSPARENT, look.dp(10f).toFloat(), look.accent) }
                "text" -> { setTextColor(look.accent); background = null }
                else -> { setTextColor(look.buttonText); background = filled(look.accent, look.dp(10f).toFloat()) }
            }
            setInAppFont(font)
            contentDescription = b.label
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { topMargin = look.dp(6f) }
            setOnClickListener { onButton(b.actions, b.label) }
        }
        DesignBlock.Divider -> View(activity).apply {
            setBackgroundColor((look.text and 0x00FFFFFF) or 0x26000000)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, look.dp(1f)).apply { setMargins(0, look.dp(8f), 0, look.dp(8f)) }
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        is DesignBlock.Spacer -> View(activity).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, look.dp(b.size.toFloat()))
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        is DesignBlock.Rating -> rating(b, font)
        is DesignBlock.Countdown -> countdown(b, font)
        is DesignBlock.Code -> code(b, font)
    }

    private fun rating(b: DesignBlock.Rating, font: InAppFont?): View {
        val box = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL; setPadding(0, 0, 0, look.dp(8f)) }
        b.label?.let { box.addView(text(it, 14f, false, 0.85f).apply { setInAppFont(font) }) }
        val row = LinearLayout(activity).apply { gravity = Gravity.CENTER }
        val faces = listOf("😠", "🙁", "😐", "🙂", "😍")
        var chosen = 0
        val cells = (1..5).map { n ->
            TextView(activity).apply {
                text = if (b.kind == "emoji") faces[n - 1] else "☆"
                gravity = Gravity.CENTER
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
                setTextColor(look.accent)
                minWidth = look.dp(48f)
                minHeight = look.dp(48f)
                isClickable = true
                isFocusable = true
                contentDescription = "Rate $n of 5"
            }
        }
        fun paint() = cells.forEachIndexed { i, c ->
            if (b.kind == "emoji") c.alpha = if (chosen == 0 || chosen == i + 1) 1f else 0.35f else c.text = if (i < chosen) "★" else "☆"
        }
        cells.forEachIndexed { i, c ->
            row.addView(c)
            c.setOnClickListener {
                if (chosen != 0) return@setOnClickListener
                chosen = i + 1
                paint()
                b.event?.let { onRate(it, chosen) }
                c.announceForAccessibility("Thanks. You rated $chosen of 5")
            }
        }
        box.addView(row)
        return box
    }

    private fun countdown(b: DesignBlock.Countdown, font: InAppFont?): View {
        val view = text("", 16f, true).apply { setInAppFont(font) }
        view.contentDescription = b.label
        val tick = object : Runnable {
            override fun run() {
                view.text = countdownWords(b.label, b.until)
                if (b.until > System.currentTimeMillis()) view.postDelayed(this, 1000)
            }
        }
        view.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) { v.post(tick) }
            override fun onViewDetachedFromWindow(v: View) { v.removeCallbacks(tick) }
        })
        view.text = countdownWords(b.label, b.until)
        return view
    }

    private fun code(b: DesignBlock.Code, font: InAppFont?): View {
        val box = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL; setPadding(0, 0, 0, look.dp(8f)) }
        b.label?.let { box.addView(text(it, 13f, false, 0.7f)) }
        val row = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            background = filled((look.text and 0x00FFFFFF) or 0x14000000, look.dp(10f).toFloat())
            setPadding(look.dp(14f), 0, look.dp(6f), 0)
        }
        row.addView(TextView(activity).apply {
            text = b.code
            typeface = Typeface.MONOSPACE
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            setTextColor(look.text)
            setTextIsSelectable(false)
            setInAppFont(font)
        }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        val copy = TextView(activity).apply {
            text = "Copy"
            gravity = Gravity.CENTER
            setTextColor(look.accent)
            typeface = Typeface.DEFAULT_BOLD
            minWidth = look.dp(64f)
            minHeight = look.dp(48f)
            isClickable = true
            isFocusable = true
            contentDescription = "Copy code ${b.code}"
            setOnClickListener {
                copyToClipboard(activity, b.code)
                text = "Copied"
                postDelayed({ text = "Copy" }, 1500)
            }
        }
        row.addView(copy)
        box.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        return box
    }
}

internal fun copyToClipboard(context: Context, value: String) {
    runCatching {
        (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("code", value))
    }
    runCatching { Toast.makeText(context, "Copied", Toast.LENGTH_SHORT).show() }
}

/** The time left, as a countdown block says it. */
internal fun countdownWords(label: String?, until: Long): String {
    val before = label?.let { "$it " } ?: ""
    val left = (until - System.currentTimeMillis()) / 1000
    if (left <= 0) return "${before}Ended"
    val d = left / 86_400
    val h = left % 86_400 / 3_600
    val m = left % 3_600 / 60
    val s = left % 60
    return before + if (d > 0) "${d}d ${h}h ${m}m" else if (h > 0) "${h}h ${"%02d".format(m)}m ${"%02d".format(s)}s" else "${m}m ${"%02d".format(s)}s"
}
