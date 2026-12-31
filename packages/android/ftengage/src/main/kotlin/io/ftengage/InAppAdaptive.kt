package io.ftengage

import android.app.Activity
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.text.Layout
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * The card of an adaptive design, drawn from its resolved look. [onButton] gets the label of the button pressed, or
 * null for a tap on a picture. [onClose] is null when there is nothing to close.
 */
internal class AdaptiveCard(
    private val activity: Activity,
    private val design: InAppDesign,
    val look: EngageLook,
    title: String,
    private val inline: Boolean,
    private val onButton: (List<EngageAction>, String?) -> Unit,
    private val onRate: (event: String, value: Int) -> Unit,
    onClose: (() -> Unit)?,
) : LinearLayout(activity) {
    private val density = activity.resources.displayMetrics.density
    private val banner = design.layout == "banner"
    private val colors = look.colors
    private val surface = argb(colors.surface)
    private val onSurface = argb(colors.onSurface)
    private val muted = argb(colors.muted)
    private val outline = argb(colors.outline)
    private val primary = argb(colors.primary)
    private val accentText = argb(colors.accentText)
    private val bodyFace = EngageTheme.typeface(activity, look.font)
    private val headingFace = EngageTheme.typeface(activity, look.headingFont) ?: bodyFace
    private val gap = dp(look.space * 1.25)
    private val side = dp(look.space * if (banner) 1.5 else 2.5)
    val radiusPx = (if (banner) minOf(20.0, look.cardRadius) else look.cardRadius).toFloat() * density
    private val buttonRadius = look.buttonRadius.toFloat() * density
    private var pager: Pager? = null

    /** What the reused picture and pager views are drawn with. */
    private val plain = Look(surface, onSurface, accentText, argb(colors.onPrimary), radiusPx, 0f, null, null, look.motion, density)

    private fun argb(hex: String) = Color.parseColor(hex)
    private fun dp(v: Double) = (v * density).toInt()
    private fun match(height: Int = ViewGroup.LayoutParams.WRAP_CONTENT) = LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, height)

    fun go(page: Int) { pager?.go(page) }

    /** The size the console chose for this window, or null. */
    val chosen: FrameSize? = if (inline) null else design.size?.on(activity, design.layout)

    init {
        orientation = VERTICAL
        layoutDirection = if (look.rtl) View.LAYOUT_DIRECTION_RTL else View.LAYOUT_DIRECTION_LTR
        if (Build.VERSION.SDK_INT >= 28) accessibilityPaneTitle = title
        val bare = design.layout == "image"
        val pages = design.pages.mapIndexed { i, blocks -> page(blocks, look.pages[i], i) }
        val content: View = if (pages.size > 1) Pager(activity, plain, pages).also { pager = it } else pages.first()
        val top = if (bare) 0 else dp(4.0)
        val edge = if (bare) 0 else side
        val inner = chosen?.padding?.let { dp(it.toDouble()) } ?: edge
        setPadding(inner, top, inner, inner)
        val close = onClose?.takeIf { design.style.closeButton != false }?.let { closer(it, bare) }
        val body: View = if (inline) content else ScrollView(activity).apply {
            isVerticalScrollBarEnabled = false
            addView(content, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        }
        if (close != null && bare) {
            // Only a picture has nothing for the button to cover, so it sits over it.
            addView(FrameLayout(activity).apply {
                addView(body, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
                addView(close, FrameLayout.LayoutParams(dp(48.0), dp(48.0), Gravity.END or Gravity.TOP))
            }, match())
        } else {
            if (close != null) {
                addView(FrameLayout(activity).apply {
                    addView(close, FrameLayout.LayoutParams(dp(48.0), dp(48.0), Gravity.END))
                }, match().apply { marginEnd = -minOf(edge, dp(12.0)) })
            } else if (!bare) {
                addView(View(activity), match(dp(8.0)))
            }
            addView(body, match())
        }
    }

    /** Never taller than 90% of the window it is in, unless the window is short. */
    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val room = MeasureSpec.getSize(heightSpec)
        val capped = if (chosen == null && !inline && look.frame.presentation != "full" && !look.frame.short && room > 0) {
            MeasureSpec.makeMeasureSpec((room * 0.9).toInt(), MeasureSpec.AT_MOST)
        } else heightSpec
        super.onMeasure(widthSpec, capped)
    }

    private fun closer(onClose: () -> Unit, overPicture: Boolean) = TextView(activity).apply {
        text = "×"
        contentDescription = "Close"
        setTextSize(TypedValue.COMPLEX_UNIT_DIP, 24f)
        setTextColor(if (overPicture) Color.WHITE else muted)
        if (overPicture) setShadowLayer(dp(4.0).toFloat(), 0f, 0f, Color.BLACK)
        gravity = Gravity.CENTER
        isClickable = true
        isFocusable = true
        setOnClickListener { onClose() }
    }

    private fun gravityOf(align: String) = when (align) { "start", "justify" -> Gravity.START; "end" -> Gravity.END; else -> Gravity.CENTER_HORIZONTAL }

    private fun text(value: String, sp: Double, color: Int, align: String, face: Typeface? = bodyFace, weight: Int = Typeface.NORMAL) = TextView(activity).apply {
        text = value
        setTextColor(color)
        // Sized here so that text scale stops at 2, which the resolved look says.
        setTextSize(TypedValue.COMPLEX_UNIT_PX, (sp * look.baseSize / 14 * look.textScale * density).toFloat())
        setTypeface(face, weight)
        gravity = gravityOf(align)
        if (align == "justify" && Build.VERSION.SDK_INT >= 26) justificationMode = Layout.JUSTIFICATION_MODE_INTER_WORD
    }

    private fun page(blocks: List<DesignBlock>, layout: EngagePageLook, index: Int): LinearLayout {
        val column = LinearLayout(activity).apply { orientation = VERTICAL }
        fun add(to: LinearLayout, view: View, spaced: Boolean, asked: Int? = null) {
            val params = view.layoutParams as? LayoutParams ?: match()
            params.topMargin = asked?.let { dp(it.toDouble()) } ?: if (to.childCount > 0 && spaced) gap else 0
            to.addView(view, params)
        }
        fun sizedView(i: Int, inRow: Boolean): View {
            val own = design.blockLayout(index, i)
            val align = layout.aligns[i] ?: if (banner) "start" else "center"
            return sized(activity, view(blocks[i], layout.aligns[i], inRow, own.font, own.box?.phone?.height != null || own.box?.wide?.height != null), blocks[i], own.box, align)
        }
        val gaps = HashMap<View, Int>()
        val views = layout.rows.map { row ->
            val made: Pair<DesignBlock?, View> = if (row.blocks.size == 1) {
                val i = row.blocks[0]
                blocks[i] to sizedView(i, inRow = false)
            } else {
                val line = Columns(row.stacked, row.blocks.map { blocks[it] })
                for (i in row.blocks) line.addView(sizedView(i, inRow = true))
                null to line
            }
            gapAbove(activity, design.blockLayout(index, row.blocks[0]).box)?.let { gaps[made.second] = it }
            made
        }
        val picture = views.indexOfFirst { it.first is DesignBlock.Image }
        if (look.frame.imageBeside && picture >= 0 && views.size > 1) {
            val rest = LinearLayout(activity).apply { orientation = VERTICAL }
            views.forEachIndexed { n, (block, view) -> if (n != picture) add(rest, view, block !is DesignBlock.Spacer, gaps[view]) }
            column.orientation = HORIZONTAL
            column.addView(views[picture].second, LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = gap })
            column.addView(rest, LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        } else {
            var previous: DesignBlock? = null
            for ((block, view) in views) {
                add(column, view, block !is DesignBlock.Spacer && previous !is DesignBlock.Spacer, gaps[view])
                previous = block
            }
        }
        return column
    }

    /** Blocks side by side, one under the other when the look says so or a button label would not fit on one line. */
    private inner class Columns(private val stacked: Boolean, private val blocks: List<DesignBlock>) : LinearLayout(activity) {
        override fun onMeasure(widthSpec: Int, heightSpec: Int) {
            val w = MeasureSpec.getSize(widthSpec)
            val each = (w - gap * (childCount - 1)) / maxOf(1, childCount)
            val cramped = blocks.indices.any { i ->
                val cell = getChildAt(i).let { (it as? SizedBlock)?.view ?: it }
                val button = (cell as? ViewGroup)?.getChildAt(0) as? TextView
                blocks[i] is DesignBlock.Button && button != null && button.paint.measureText(button.text.toString()) + button.paddingLeft + button.paddingRight > each
            }
            val down = stacked || (w > 0 && cramped)
            orientation = if (down) VERTICAL else HORIZONTAL
            for (i in 0 until childCount) {
                val child = getChildAt(i)
                child.layoutParams = LayoutParams(if (down) ViewGroup.LayoutParams.MATCH_PARENT else 0, ViewGroup.LayoutParams.WRAP_CONTENT, if (down) 0f else 1f).apply {
                    if (i > 0) { if (down) topMargin = gap else marginStart = gap }
                }
            }
            super.onMeasure(widthSpec, heightSpec)
        }
    }

    private fun view(block: DesignBlock, asked: String?, inRow: Boolean, font: InAppFont?, tall: Boolean = false): View {
        val align = asked ?: if (banner) "start" else "center"
        return when (block) {
            is DesignBlock.Heading -> text(block.text, 20.0, onSurface, align, headingFace, Typeface.BOLD).apply {
                isFocusable = true
                if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
                set(font)
            }
            is DesignBlock.Body -> body(block.text, align, font, tall)
            is DesignBlock.Image -> AspectImage(activity, plain, block) { actions, _ -> onButton(actions, null) }
            is DesignBlock.Button -> button(block, asked, align, inRow, font)
            DesignBlock.Divider -> View(activity).apply {
                setBackgroundColor(outline)
                layoutParams = match(maxOf(1, dp(1.0)))
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            is DesignBlock.Spacer -> View(activity).apply {
                layoutParams = match(dp(block.size.toDouble()))
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            is DesignBlock.Rating -> rating(block, align, font)
            is DesignBlock.Countdown -> countdown(block, align, font)
            is DesignBlock.Code -> code(block, align, font)
        }
    }

    /** A size the design names is exact; only the person's text size setting grows it, up to the same limit. */
    private fun TextView.set(font: InAppFont?) = setInAppFont(font, (look.textScale * density).toFloat())

    private fun body(value: String, align: String, font: InAppFont?, tall: Boolean): View {
        val view = text(value, 14.0, muted, align).apply { set(font) }
        val lines = look.frame.maxLines?.takeUnless { tall } ?: return view
        view.maxLines = lines
        view.ellipsize = TextUtils.TruncateAt.END
        val more = text("More", 14.0, accentText, align).apply {
            visibility = View.GONE
            minHeight = dp(44.0)
            gravity = gravityOf(align) or Gravity.CENTER_VERTICAL
            isClickable = true
            isFocusable = true
            setOnClickListener { view.maxLines = Int.MAX_VALUE; visibility = View.GONE }
        }
        view.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            val l = view.layout ?: return@addOnLayoutChangeListener
            if (more.visibility == View.GONE && view.maxLines == lines && l.lineCount > 0 && l.getEllipsisCount(l.lineCount - 1) > 0) view.post { more.visibility = View.VISIBLE }
        }
        return LinearLayout(activity).apply {
            orientation = VERTICAL
            addView(view, match())
            addView(more, match())
        }
    }

    private fun filled(color: Int, radius: Float, stroke: Int? = null, width: Double = 1.0) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = radius
        stroke?.let { setStroke(maxOf(1, dp(width)), it) }
    }

    /** Full width, unless the design asks for a side or it is a banner: then the button is as wide as its label. */
    private fun button(b: DesignBlock.Button, asked: String?, align: String, inRow: Boolean, font: InAppFont?): View {
        val view = text(b.label, 14.0, when (b.style) { "secondary", "text" -> accentText; else -> argb(colors.onPrimary) }, "center", bodyFace, Typeface.BOLD).apply {
            gravity = Gravity.CENTER
            minHeight = dp(look.buttonHeight)
            setPadding(dp(16.0), dp(8.0), dp(16.0), dp(8.0))
            isClickable = true
            isFocusable = true
            set(font)
            contentDescription = b.label
            background = when (b.style) {
                "secondary" -> filled(Color.TRANSPARENT, buttonRadius, accentText, 1.5)
                "text" -> null
                else -> filled(primary, buttonRadius, onSurface.takeIf { look.primaryOutline })
            }
            setOnClickListener { onButton(b.actions, b.label) }
        }
        val hug = !inRow && (banner || asked != null)
        return FrameLayout(activity).apply {
            addView(view, FrameLayout.LayoutParams(if (hug) ViewGroup.LayoutParams.WRAP_CONTENT else ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, gravityOf(align)))
        }
    }

    private fun label(value: String, align: String) = text(value, 13.0, muted, align).apply { setPadding(0, 0, 0, dp(4.0)) }

    private fun rating(b: DesignBlock.Rating, align: String, font: InAppFont?): View {
        val box = LinearLayout(activity).apply { orientation = VERTICAL }
        b.label?.let { box.addView(label(it, align).apply { set(font) }, match()) }
        val row = LinearLayout(activity).apply { gravity = gravityOf(align) }
        val faces = listOf("😠", "🙁", "😐", "🙂", "😍")
        var chosen = 0
        val cells = (1..5).map { n ->
            TextView(activity).apply {
                text = if (b.kind == "emoji") faces[n - 1] else "☆"
                gravity = Gravity.CENTER
                setTextSize(TypedValue.COMPLEX_UNIT_DIP, 28f)
                setTextColor(if (b.kind == "emoji") onSurface else muted)
                if (b.kind == "emoji") alpha = 0.6f
                minWidth = dp(44.0)
                minHeight = dp(48.0)
                isClickable = true
                isFocusable = true
                contentDescription = "Rate $n of 5"
            }
        }
        cells.forEachIndexed { i, cell ->
            row.addView(cell, LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { width = dp(48.0); weight = 0f })
            cell.setOnClickListener {
                if (chosen != 0) return@setOnClickListener
                chosen = i + 1
                cells.forEachIndexed { n, c ->
                    if (b.kind == "emoji") {
                        c.alpha = if (n == i) 1f else 0.35f
                    } else if (n <= i) {
                        c.text = "★"
                        c.setTextColor(Color.rgb(245, 179, 1))
                    }
                }
                b.event?.let { onRate(it, chosen) }
                cell.announceForAccessibility("Thanks. You rated $chosen of 5")
            }
        }
        box.addView(row, match())
        return box
    }

    private fun countdown(b: DesignBlock.Countdown, align: String, font: InAppFont?): View {
        val box = LinearLayout(activity).apply { orientation = VERTICAL }
        b.label?.let { box.addView(label(it, align), match()) }
        val view = text(countdownWords(null, b.until), 26.0, onSurface, align, bodyFace, Typeface.BOLD).apply { set(font) }
        val tick = object : Runnable {
            override fun run() {
                view.text = countdownWords(null, b.until)
                if (b.until > System.currentTimeMillis()) view.postDelayed(this, 1000)
            }
        }
        view.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) { v.post(tick) }
            override fun onViewDetachedFromWindow(v: View) { v.removeCallbacks(tick) }
        })
        box.addView(view, match())
        return box
    }

    private fun code(b: DesignBlock.Code, align: String, font: InAppFont?): View {
        val box = LinearLayout(activity).apply { orientation = VERTICAL }
        b.label?.let { box.addView(label(it, align), match()) }
        val row = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.TRANSPARENT)
                cornerRadius = buttonRadius
                setStroke(maxOf(1, dp(1.5)), outline, dp(6.0).toFloat(), dp(4.0).toFloat())
            }
            setPadding(dp(10.0), dp(6.0), dp(10.0), dp(6.0))
        }
        row.addView(text(b.code, 16.0, onSurface, "start", Typeface.MONOSPACE, Typeface.BOLD).apply { set(font) }, LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        val copy = text("Copy", 13.0, argb(colors.onPrimary), "center", bodyFace, Typeface.BOLD).apply {
            gravity = Gravity.CENTER
            minWidth = dp(64.0)
            minHeight = dp(44.0)
            setPadding(dp(12.0), dp(6.0), dp(12.0), dp(6.0))
            background = filled(primary, buttonRadius)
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
        box.addView(row, match())
        return box
    }
}

/** An adaptive message over the app: the scrim, the card and where it sits. Re-resolved when the app handles a configuration change itself. */
internal class AdaptiveShell(private val activity: Activity, private val build: (AdaptiveShell) -> Unit) : FrameLayout(activity) {
    var cardView: AdaptiveCard? = null

    init { build(this) }

    override fun onConfigurationChanged(newConfig: Configuration?) {
        super.onConfigurationChanged(newConfig)
        post {
            removeAllViews()
            build(this)
        }
    }

    /** Lays [card] out as its look says. [dismiss] is run by a tap beside a dialog or sheet. */
    fun place(card: AdaptiveCard, design: InAppDesign, dismiss: () -> Unit) {
        cardView = card
        val look = card.look
        val frame = look.frame
        val density = resources.displayMetrics.density
        fun dp(v: Double) = (v * density).toInt()
        @Suppress("DEPRECATION")
        val insets = activity.window?.decorView?.rootWindowInsets?.let { intArrayOf(it.systemWindowInsetLeft, it.systemWindowInsetTop, it.systemWindowInsetRight, it.systemWindowInsetBottom) } ?: IntArray(4)
        layoutDirection = if (look.rtl) View.LAYOUT_DIRECTION_RTL else View.LAYOUT_DIRECTION_LTR
        val chosen = card.chosen
        val radius = chosen?.radius?.let { dp(it.toDouble()).toFloat() } ?: card.radiusPx
        chosen?.let { showPictures(card, it.fit, it.aspect) }
        card.background = GradientDrawable().apply {
            setColor(Color.parseColor(look.colors.surface))
            when (frame.presentation) {
                "full" -> {}
                "sheet" -> cornerRadii = floatArrayOf(radius, radius, radius, radius, 0f, 0f, 0f, 0f)
                else -> cornerRadius = radius
            }
        }
        card.elevation = if (frame.presentation == "full") 0f else dp(12.0).toFloat()
        card.isClickable = true
        val vertical = when {
            frame.place.startsWith("top") -> Gravity.TOP
            frame.place.startsWith("bottom") -> Gravity.BOTTOM
            else -> Gravity.CENTER_VERTICAL
        }
        val horizontal = if (chosen == null && frame.place.endsWith("End")) Gravity.END else Gravity.CENTER_HORIZONTAL
        val modal = frame.presentation == "dialog" || frame.presentation == "sheet"
        if (modal) {
            setBackgroundColor(Color.argb(((design.style.overlay ?: 0.45f) * 255).toInt(), 0, 0, 0))
            isClickable = true
            if (design.style.dismissOnTapOutside != false) setOnClickListener { dismiss() }
        }
        when (frame.presentation) {
            "full" -> {
                setBackgroundColor(Color.parseColor(look.colors.surface))
                isClickable = true
                card.setPadding(card.paddingLeft + insets[0], card.paddingTop + insets[1], card.paddingRight + insets[2], card.paddingBottom + insets[3])
                card.gravity = Gravity.CENTER_VERTICAL
            }
            "sheet" -> {
                card.setPadding(card.paddingLeft, card.paddingTop, card.paddingRight, maxOf(card.paddingBottom, insets[3]))
                setPadding(insets[0], maxOf(dp(16.0), insets[1]), insets[2], 0)
            }
            else -> {
                val gap = dp(chosen?.margin?.toDouble() ?: 16.0)
                setPadding(maxOf(gap, insets[0]), maxOf(gap, insets[1]), maxOf(gap, insets[2]), maxOf(gap, insets[3]))
            }
        }
        val full = frame.presentation == "full"
        val usual = if (full || (frame.presentation == "sheet" && frame.window == "compact")) ViewGroup.LayoutParams.MATCH_PARENT else dp(frame.width)
        val width = if (full) usual else chosen?.width?.let { dp(it.toDouble()) } ?: usual
        val height = if (full) ViewGroup.LayoutParams.MATCH_PARENT else chosen?.height?.let { dp(it.toDouble()) } ?: ViewGroup.LayoutParams.WRAP_CONTENT
        val anchored = if (frame.presentation == "sheet") vertical else gravityFor(chosen?.position, vertical)
        addView(card, LayoutParams(width, height, anchored or horizontal))
    }
}
