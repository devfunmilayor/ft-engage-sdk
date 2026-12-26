package io.ftengage.rn

// A copy of the Android SDK's Skeleton.kt. Change the two together.

/** What a hidden area was, so replay can draw a placeholder of its shape. */
internal enum class MaskKind(val wire: String) { TEXT("text"), AMOUNT("amount"), FIELD("field"), CARD("card"), KEYPAD("keypad"), SURFACE("surface"), IMAGE("image") }

/**
 * The placeholder drawn over one hidden area, in frame pixels. It carries no text and no length: hidden text and
 * amounts get a fixed width.
 */
internal data class MaskShape(val kind: MaskKind, val x: Int, val y: Int, val width: Int, val height: Int, val radius: Int)

/** The placeholder for an area in frame pixels, where [scale] is frame pixels for each dp. */
internal fun maskShape(kind: MaskKind, left: Float, top: Float, width: Float, height: Float, radius: Float = 0f, scale: Float = 1f): MaskShape {
    var y = top
    var w = width
    var h = height
    var r = radius * scale
    if (kind == MaskKind.TEXT || kind == MaskKind.AMOUNT) {
        h = minOf(height, maxOf(8 * scale, minOf(18 * scale, height * 0.62f)))
        y = top + (height - h) / 2
        if (kind == MaskKind.AMOUNT) {
            w = minOf(width, (if (height < 28 * scale) 72 else 128) * scale)
            r = minOf(6 * scale, h / 2)
        } else {
            w = minOf(width, 80 * scale)
            r = h / 2
        }
    }
    return MaskShape(
        kind, maxOf(0, Math.round(left)), maxOf(0, Math.round(y)), maxOf(1, Math.round(w)), maxOf(1, Math.round(h)),
        maxOf(0, Math.round(minOf(r, minOf(w, h) / 2))),
    )
}

private val AMOUNTS = Regex(
    "(?:[₦\$€£¥₵]|\\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\b)\\s?-?\\d[\\d,]*(?:\\.\\d+)?(?:\\s?[kmb]\\b)?" +
        "|(?<![\\d.,])\\d[\\d,]*(?:\\.\\d+)?\\s?(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\b" +
        "|(?<![\\d.,])\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?(?![\\d,])" +
        "|(?<![\\d.,/:-])\\d+\\.\\d{2}(?![\\d./])",
    RegexOption.IGNORE_CASE,
)
private val AMOUNT_LABEL = Regex("\\b(?:amount|balance|salary|income)\\b", RegexOption.IGNORE_CASE)

/** The amounts of money in [text]. */
internal fun amountSpans(text: String): List<IntRange> = AMOUNTS.findAll(text).map { it.range }.toList()

/** Whether a field with these words holds money. */
internal fun amountLabel(label: String): Boolean = AMOUNT_LABEL.containsMatchIn(label)
