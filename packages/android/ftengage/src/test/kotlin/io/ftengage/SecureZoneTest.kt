package io.ftengage

import android.app.Activity
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.GridLayout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SecureZoneTest {
    @Test fun keypadsAndMarkedAreasGiveAZoneAndOtherTouchesDoNot() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val pad = GridLayout(activity).apply {
            columnCount = 3
            for (d in "1234567890") addView(Button(activity).apply { text = d.toString() }, GridLayout.LayoutParams().apply { width = 200; height = 100 })
        }
        val marked = FrameLayout(activity).apply {
            engageSensitive = true
            addView(Button(activity).apply { text = "Show" }, 200, 80)
        }
        val column = FrameLayout(activity).apply {
            addView(marked, FrameLayout.LayoutParams(600, 200))
            addView(pad, FrameLayout.LayoutParams(600, 400).apply { topMargin = 900 })
        }
        activity.setContentView(column)
        val root = activity.window.decorView
        root.measure(View.MeasureSpec.makeMeasureSpec(1080, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(2000, View.MeasureSpec.EXACTLY))
        root.layout(0, 0, 1080, 2000)
        val at = windowArea(pad)
        assertEquals(at, secureZone(root, at.left + 20, at.top + 20, "1"))
        val box = windowArea(marked)
        assertEquals(box, secureZone(root, box.left + 10, box.top + 10, "Show"))
        assertNull(secureZone(root, 900, 700, null))
        assertTrue(keyLabel("5"))
        assertFalse(keyLabel("Continue"))
    }
}
