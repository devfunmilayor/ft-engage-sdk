package io.ftengage

import android.graphics.Rect
import android.text.InputType
import android.text.method.PasswordTransformationMethod
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.TextView

private const val SECURE_TAG = "engage-secure"
private val WORD = Regex("\\p{L}{2,}")
private val DIGITS = Regex("\\d+")

/**
 * Marks a custom PIN pad or other secret keyboard. Recordings cover it as a whole and keep touches on it as the area
 * only, never a key or a position.
 */
var View.engageSecureEntry: Boolean
    get() = tag == SECURE_TAG
    set(value) {
        tag = if (value) SECURE_TAG else null
    }

/**
 * Shows amounts inside this view in recordings. Passwords, card, account and identity numbers, email and phone stay
 * covered.
 */
var View.engageVisible: Boolean
    get() = getTag(VISIBLE_KEY) == true
    set(value) = setTag(VISIBLE_KEY, value)

private const val VISIBLE_KEY = 0x7f0e7601

/** A password, one-time code or card field. */
internal fun secretEntryField(view: View): Boolean {
    if (view !is EditText) return false
    if (view.transformationMethod is PasswordTransformationMethod) return true
    val variation = view.inputType and InputType.TYPE_MASK_VARIATION
    val text = view.inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT
    if (text && (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD || variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
            variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD)) return true
    return secretEntry(listOfNotNull(view.hint, view.contentDescription).joinToString(" "))
}

/** The window area a touch is measured against. */
internal fun windowArea(view: View): Rect {
    val at = IntArray(2)
    view.getLocationInWindow(at)
    return Rect(at[0], at[1], at[0] + view.width, at[1] + view.height)
}

/** Nine or more different single digits and no larger numbers: the keys of a number pad. */
private class Keys {
    val digits = HashSet<String>()
    var numbers = false
    var area: Rect? = null

    fun add(text: String, at: Rect) {
        if (!DIGITS.matches(text)) return
        if (text.length > 1) {
            numbers = true
            return
        }
        digits += text
        area = area?.apply { union(at) } ?: Rect(at)
    }

    val pad: Rect? get() = if (!numbers && digits.size >= 9) area else null
}

private fun keysUnder(view: View, keys: Keys) {
    if (view.visibility != View.VISIBLE) return
    if (view is TextView && view !is EditText) keys.add(view.text?.toString()?.trim().orEmpty(), windowArea(view))
    if (view is ViewGroup) for (i in 0 until view.childCount) keysUnder(view.getChildAt(i), keys)
}

/** The smallest box that holds a number pad. */
private fun smallestPad(view: View): Rect? {
    if (view !is ViewGroup || view.visibility != View.VISIBLE) return null
    for (i in 0 until view.childCount) smallestPad(view.getChildAt(i))?.let { return it }
    val keys = Keys()
    keysUnder(view, keys)
    return if (keys.pad != null) windowArea(view) else null
}

/**
 * The secret area a touch at [x], [y] (window pixels) belongs to, or null when its position may be kept. On a secret
 * screen whose keys cannot be found, only a button with a word on it keeps its position; anything else counts as the
 * lower part of the screen.
 */
internal fun secureZone(root: View, x: Int, y: Int, label: String?): Rect? {
    var secret = false
    var typed = false
    var marked: Rect? = null
    var pad: Rect? = null
    fun visit(view: View) {
        if (view.visibility != View.VISIBLE || view.alpha < 0.01f) return
        val area = windowArea(view)
        if (view.engageSensitive || view.engageSecureEntry) {
            typed = true
            if (area.contains(x, y)) marked = area
            return
        }
        if (secretEntryField(view)) {
            typed = true
            if (area.contains(x, y)) marked = area
        }
        if (view is TextView && view !is EditText && secretText(view.text?.toString().orEmpty())) secret = true
        if (view.javaClass.name.contains("AndroidComposeView")) {
            val keys = Keys()
            val read = composeNodes(view) { at, names, text ->
                if ("Password" in names) {
                    typed = true
                    if (at.contains(x, y)) marked = Rect(at)
                }
                if (text != null) {
                    if (secretText(text)) secret = true
                    keys.add(text.trim(), at)
                }
            }
            if (!read && area.contains(x, y)) marked = area
            keys.pad?.let { if (it.contains(x, y)) pad = it }
        }
        if (view is ViewGroup) for (i in 0 until view.childCount) visit(view.getChildAt(i))
    }
    visit(root)
    marked?.let { return it }
    (pad ?: smallestPad(root)?.takeIf { it.contains(x, y) })?.let { return it }
    if (typed || !secret) return null
    if (label != null && WORD.containsMatchIn(label)) return null
    return Rect(0, (root.height * 0.4f).toInt(), root.width, root.height)
}
