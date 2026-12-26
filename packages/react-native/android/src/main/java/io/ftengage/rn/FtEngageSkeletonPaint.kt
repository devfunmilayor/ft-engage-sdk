package io.ftengage.rn

// A copy of the Android SDK's SkeletonPaint.kt. Change the two together.

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF

/** One area to hide, in window pixels. [radius] is in frame dp. */
internal data class MaskArea(val rect: Rect, val kind: MaskKind, val radius: Float = 8f)

/** The colour around [area], read only from pixels outside every hidden area. */
private fun surfaceColour(bitmap: Bitmap, area: Rect, all: List<Rect>): Int {
    val found = ArrayList<Int>()
    fun take(x: Float, y: Float) {
        val px = x.toInt()
        val py = y.toInt()
        if (x < 0 || y < 0 || px >= bitmap.width || py >= bitmap.height || all.any { it.contains(px, py) }) return
        found += bitmap.getPixel(px, py)
    }
    for (n in 0..12) {
        val x = area.left + area.width() * n / 12f
        val y = area.top + area.height() * n / 12f
        take(x, area.top - 3f)
        take(x, area.bottom + 3f)
        take(area.left - 3f, y)
        take(area.right + 3f, y)
    }
    if (found.isEmpty()) return Color.rgb(242, 242, 242)
    fun median(channel: (Int) -> Int) = found.map(channel).sorted()[found.size / 2]
    return Color.rgb(median(Color::red), median(Color::green), median(Color::blue))
}

private class Ink(surface: Int) {
    private val dark = luminanceOf(surface) < 0.35
    private val toward = if (dark) 255 else 0

    private fun mix(surface: Int, t: Float): Int {
        fun one(v: Int) = Math.round(v + (toward - v) * t)
        return Color.rgb(one(Color.red(surface)), one(Color.green(surface)), one(Color.blue(surface)))
    }

    val base = mix(surface, if (dark) 0.13f else 0.11f)
    val light = mix(surface, if (dark) 0.24f else 0.04f)
    val line = mix(surface, if (dark) 0.20f else 0.16f)
    val mark = mix(surface, if (dark) 0.50f else 0.42f)
}

private fun luminanceOf(colour: Int): Double {
    fun linear(v: Int): Double {
        val s = v / 255.0
        return if (s <= 0.04045) s / 12.92 else Math.pow((s + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(Color.red(colour)) + 0.7152 * linear(Color.green(colour)) + 0.0722 * linear(Color.blue(colour))
}

private fun Canvas.draw(shape: MaskShape, ink: Ink, scale: Float) {
    val box = RectF(shape.x.toFloat(), shape.y.toFloat(), (shape.x + shape.width).toFloat(), (shape.y + shape.height).toFloat())
    val r = shape.radius.toFloat()
    val bar = minOf(box.height() * 0.3f, 12 * scale)
    val paint = Paint().apply { isAntiAlias = true }
    fun fill(colour: Int) = paint.apply { color = colour; style = Paint.Style.FILL }
    fun stroke(colour: Int, width: Float) = paint.apply { color = colour; style = Paint.Style.STROKE; strokeWidth = width }
    fun pill(x: Float, y: Float, w: Float, h: Float) = drawRoundRect(RectF(x, y, x + w, y + h), h / 2, h / 2, fill(ink.base))
    when (shape.kind) {
        MaskKind.FIELD -> {
            drawRoundRect(box, r, r, fill(ink.light))
            drawRoundRect(RectF(box).apply { inset(scale / 2, scale / 2) }, r, r, stroke(ink.line, scale))
            pill(box.left + 12 * scale, box.centerY() - bar / 2, box.width() * 0.4f, bar)
        }
        MaskKind.CARD -> {
            val group = box.width() / 4.75f
            for (i in 0 until 4) pill(box.left + i * group * 1.25f, box.top, group, box.height())
        }
        MaskKind.KEYPAD -> {
            drawRoundRect(box, r, r, fill(ink.light))
            val cw = box.width() / 3
            val ch = box.height() / 4
            val dot = minOf(minOf(cw, ch) * 0.25f, 14 * scale)
            for (i in 0 until 12) drawCircle(box.left + (i % 3 + 0.5f) * cw, box.top + (i / 3 + 0.5f) * ch, dot, fill(ink.base))
        }
        MaskKind.SURFACE, MaskKind.IMAGE -> {
            drawRoundRect(box, r, r, fill(ink.light))
            if (box.height() >= 56 * scale) {
                pill(box.left + box.width() * 0.2f, box.centerY() - bar, box.width() * 0.6f, bar * 0.8f)
                pill(box.left + box.width() * 0.3f, box.centerY() + bar * 0.4f, box.width() * 0.4f, bar * 0.8f)
            }
        }
        MaskKind.TEXT, MaskKind.AMOUNT -> drawRoundRect(box, r, r, fill(ink.base))
    }
    if (box.height() < 14 * scale || box.width() < 56 * scale) return
    val x = box.right - 10 * scale
    val y = box.top + 7 * scale
    drawRoundRect(RectF(x - 3.5f * scale, y - 1.25f * scale, x + 3.5f * scale, y + 4.25f * scale), scale, scale, fill(ink.mark))
    drawArc(RectF(x - 2.2f * scale, y - 3.4f * scale, x + 2.2f * scale, y + 1f * scale), 180f, 180f, false, stroke(ink.mark, 1.2f * scale))
}

/**
 * Covers every area with the colour around it, then draws a placeholder in the shape of what was there. Nothing under
 * an area survives. [ratio] is frame pixels for each window pixel and [scale] frame pixels for each dp.
 */
internal fun paintSkeletons(bitmap: Bitmap, areas: List<MaskArea>, ratio: Float, scale: Float): List<MaskShape> {
    val covers = areas.map {
        Rect((it.rect.left * ratio - 1).toInt(), (it.rect.top * ratio - 1).toInt(), Math.ceil(it.rect.right * ratio + 1.0).toInt(), Math.ceil(it.rect.bottom * ratio + 1.0).toInt())
    }
    val surfaces = covers.map { surfaceColour(bitmap, it, covers) }
    val canvas = Canvas(bitmap)
    covers.forEachIndexed { i, cover -> canvas.drawRect(cover, Paint().apply { color = surfaces[i] }) }
    return areas.mapIndexed { i, area ->
        val r = area.rect
        maskShape(area.kind, r.left * ratio, r.top * ratio, r.width() * ratio, r.height() * ratio, area.radius, scale)
            .also { canvas.draw(it, Ink(surfaces[i]), scale) }
    }
}
