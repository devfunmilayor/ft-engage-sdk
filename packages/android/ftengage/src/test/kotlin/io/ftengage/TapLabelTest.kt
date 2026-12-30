package io.ftengage

import android.app.Activity
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class TapLabelTest {
    private val activity = Robolectric.buildActivity(Activity::class.java).setup().get()

    @Test fun whatWasTypedIsNeverATapLabel() {
        val field = EditText(activity).apply { setText("Ngozi"); hint = "Recipient" }
        assertNull(tapLabel(field))
    }

    @Test fun buttonsAreNamedAndListRowsAreNot() {
        assertEquals("Send", tapLabel(Button(activity).apply { text = "Send" }))
        val row = TextView(activity).apply { text = "Ngozi" }
        val list = object : ListView(activity) {
            fun hold(view: TextView) { addViewInLayout(view, 0, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT)) }
        }
        LinearLayout(activity).addView(list)
        list.hold(row)
        assertNull(tapLabel(row))
    }
}
