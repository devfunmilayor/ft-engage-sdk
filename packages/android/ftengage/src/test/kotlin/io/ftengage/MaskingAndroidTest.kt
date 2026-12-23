package io.ftengage

import android.app.Activity
import android.graphics.Rect
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MaskingAndroidTest {
    private fun covered(rects: List<Rect>, view: View): Boolean {
        val at = IntArray(2)
        view.getLocationInWindow(at)
        val cx = at[0] + view.width / 2
        val cy = at[1] + view.height / 2
        return rects.any { it.contains(cx, cy) }
    }

    @Test fun inputsSensitiveViewsAndPersonalDataAreCoveredPlainWordsAreNot() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val plain = TextView(activity).apply { text = "Welcome back" }
        val password = EditText(activity).apply { setText("hunter2") }
        val email = TextView(activity).apply { text = "Signed in as ada@example.com" }
        val card = FrameLayout(activity).apply {
            engageSensitive = true
            addView(TextView(activity).apply { text = "Nothing personal" })
        }
        val column = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            for (v in listOf(plain, password, email, card)) addView(v, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 120))
        }
        activity.setContentView(column)
        val root = activity.window.decorView
        root.measure(View.MeasureSpec.makeMeasureSpec(1080, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(2000, View.MeasureSpec.EXACTLY))
        root.layout(0, 0, 1080, 2000)
        val masks = maskRects(root, PrivacyLevel.INPUTS)
        assertTrue(covered(masks, password))
        assertTrue(covered(masks, email))
        assertTrue(covered(masks, card))
        assertFalse(covered(masks, plain))
        assertTrue(covered(maskRects(root, PrivacyLevel.TEXT), plain))
        val seen = maskRects(root, PrivacyLevel.SENSITIVE)
        assertFalse(covered(seen, plain))
        assertTrue(covered(seen, card))
        plain.visibility = View.GONE
        assertFalse(covered(maskRects(root, PrivacyLevel.TEXT), plain))
    }
}

class SensitiveRulesTest {
    @Test fun onlySensitiveValuesAreCovered() {
        assertTrue(sensitiveSpans("Balance ₦250,000.00 on 2026-12-23").isEmpty())
        assertTrue(sensitiveSpans("Sent to ada@example.com").size == 1)
        assertTrue(sensitiveSpans("BVN 22345678901").size == 1)
        assertTrue(hideField("1234", "Transaction PIN"))
        assertFalse(hideField("Ada", "First name"))
    }
}
