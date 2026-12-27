package io.ftengage

import android.app.Activity
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView

/** The window's safe edges in pixels: left, top, right, bottom. */
@Suppress("DEPRECATION")
internal fun safeEdges(activity: Activity): IntArray = activity.window?.decorView?.rootWindowInsets?.let {
    intArrayOf(it.systemWindowInsetLeft, it.systemWindowInsetTop, it.systemWindowInsetRight, it.systemWindowInsetBottom)
} ?: IntArray(4)

/** The size for this window in dp, or null when there is none for it. */
internal fun InAppSize.on(activity: Activity, layout: String): FrameSize? {
    val metrics = activity.resources.displayMetrics
    val density = metrics.density.toDouble()
    val root = activity.window?.decorView
    val width = root?.width?.takeIf { it > 0 } ?: metrics.widthPixels
    val height = root?.height?.takeIf { it > 0 } ?: metrics.heightPixels
    val edges = safeEdges(activity)
    return resolve(
        layout, width / density, height / density,
        safeLeft = edges[0] / density, safeTop = edges[1] / density, safeRight = edges[2] / density, safeBottom = edges[3] / density,
        textScale = activity.resources.configuration.fontScale.toDouble(),
    )
}

internal fun gravityFor(position: String?, usual: Int): Int = when (position) {
    "top" -> Gravity.TOP
    "bottom" -> Gravity.BOTTOM
    "center" -> Gravity.CENTER_VERTICAL
    else -> usual
}

/** Shows every picture inside [view] the way the console asked. */
internal fun showPictures(view: View, fit: String?, aspect: Double?) {
    if (fit == null && aspect == null) return
    if (view is AspectImage) view.choose(fit?.let { if (it == "contain") ImageView.ScaleType.FIT_CENTER else ImageView.ScaleType.CENTER_CROP }, aspect?.let { (1 / it).toFloat() })
    if (view is ViewGroup) (0 until view.childCount).forEach { showPictures(view.getChildAt(it), fit, aspect) }
}
