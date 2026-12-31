package io.ftengage

import android.app.Activity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

private fun DesignBlock.kind() = when (this) {
    is DesignBlock.Heading -> "heading"
    is DesignBlock.Body -> "text"
    is DesignBlock.Image -> "image"
    is DesignBlock.Button -> "button"
    DesignBlock.Divider -> "divider"
    is DesignBlock.Spacer -> "spacer"
    is DesignBlock.Rating -> "rating"
    is DesignBlock.Countdown -> "countdown"
    is DesignBlock.Code -> "code"
}

/** Words that do not fit the chosen height scroll inside it, without the card taking the drag. */
private class InnerScroll(activity: Activity) : ScrollView(activity) {
    override fun onInterceptTouchEvent(ev: MotionEvent): Boolean {
        if (canScrollVertically(1) || canScrollVertically(-1)) parent?.requestDisallowInterceptTouchEvent(true)
        return super.onInterceptTouchEvent(ev)
    }
}

/** The label of a button, wherever it sits in what was built for the block. */
internal fun labelIn(view: View): TextView? = view as? TextView ?: (view as? ViewGroup)?.getChildAt(0)?.let(::labelIn)

/**
 * Holds one block at the size chosen for it, aligned in the room it has. [view] is what was built for the block;
 * without a box it is returned untouched by [sized].
 */
internal class SizedBlock(
    private val activity: Activity,
    val view: View,
    private val block: DesignBlock,
    private val box: InAppBlockBox,
    private val align: String,
) : ViewGroup(activity) {
    private val density = activity.resources.displayMetrics.density
    private val words = block is DesignBlock.Heading || block is DesignBlock.Body
    private val inner: View = if (words && (box.phone.height != null || box.wide.height != null)) InnerScroll(activity).apply {
        isVerticalScrollBarEnabled = true
        addView(view, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT))
    } else view
    private val usualHeight = view.layoutParams?.height ?: LayoutParams.WRAP_CONTENT

    init { addView(inner) }

    private val window get() = (activity.window?.decorView?.width?.takeIf { it > 0 } ?: resources.displayMetrics.widthPixels) / density.toDouble()

    fun size(room: Int): ElementSize? = box.resolve(block.kind(), window, room / density.toDouble(), resources.configuration.fontScale.toDouble())

    private fun dp(v: Int) = (v * density + 0.5f).toInt()

    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val room = MeasureSpec.getSize(widthSpec)
        val size = size(room)
        val w = size?.width?.let(::dp)
        val h = size?.height?.let(::dp)
        val least = when (block) { is DesignBlock.Rating -> dp(260); is DesignBlock.Code -> dp(160); else -> 0 }
        val shrink = if (w != null && w < least) w.toFloat() / least else 1f
        val across = if (w == null) MeasureSpec.makeMeasureSpec(room, MeasureSpec.EXACTLY) else MeasureSpec.makeMeasureSpec(if (shrink < 1f) least else w, MeasureSpec.EXACTLY)
        var down = if (usualHeight > 0) MeasureSpec.makeMeasureSpec(usualHeight, MeasureSpec.EXACTLY) else MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED)

        if (block is DesignBlock.Button) {
            labelIn(view)?.let { label ->
                if (h != null) {
                    label.minHeight = h
                    label.minimumHeight = 0
                    label.setPadding(label.paddingLeft, dp(2), label.paddingRight, dp(2))
                }
                if (w != null) (label.layoutParams as? FrameLayout.LayoutParams)?.width = LayoutParams.MATCH_PARENT
            }
        } else if (h != null) {
            when (block) {
                is DesignBlock.Rating, is DesignBlock.Countdown, is DesignBlock.Code -> {
                    inner.measure(across, down)
                    if (inner.measuredHeight < h) down = MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY)
                }
                else -> down = MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY)
            }
        }
        if (block is DesignBlock.Image) (view as? AspectImage)?.fix(h, size?.fit?.let { if (it == "contain") ImageView.ScaleType.FIT_CENTER else ImageView.ScaleType.CENTER_CROP })
        inner.measure(across, down)
        inner.pivotX = 0f
        inner.pivotY = 0f
        inner.scaleX = shrink
        inner.scaleY = shrink
        setMeasuredDimension(room, if (inner.visibility == View.GONE) 0 else (inner.measuredHeight * shrink).toInt())
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val drawn = (inner.measuredWidth * inner.scaleX).toInt()
        val free = (r - l) - drawn
        val rtl = layoutDirection == View.LAYOUT_DIRECTION_RTL
        val left = when (align) {
            "start", "justify" -> if (rtl) free else 0
            "end" -> if (rtl) 0 else free
            else -> free / 2
        }
        inner.layout(left, 0, left + inner.measuredWidth, inner.measuredHeight)
    }
}

/** [view] as it was when the block has no box; otherwise held to its size, keeping the margins it had. */
internal fun sized(activity: Activity, view: View, block: DesignBlock, box: InAppBlockBox?, align: String): View {
    if (box == null) return view
    val usual = view.layoutParams
    val held = SizedBlock(activity, view, block, box, align)
    held.layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
        (usual as? ViewGroup.MarginLayoutParams)?.let { setMargins(it.leftMargin, it.topMargin, it.rightMargin, it.bottomMargin) }
    }
    return held
}

/** The space the console asked for above this block, in dp. */
internal fun gapAbove(activity: Activity, box: InAppBlockBox?): Int? {
    val metrics = activity.resources.displayMetrics
    val width = (activity.window?.decorView?.width?.takeIf { it > 0 } ?: metrics.widthPixels) / metrics.density.toDouble()
    return box?.boxFor(width)?.gap
}
