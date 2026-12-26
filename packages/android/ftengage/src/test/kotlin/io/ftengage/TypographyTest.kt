package io.ftengage

import android.app.Activity
import android.graphics.Typeface
import android.util.TypedValue
import android.widget.TextView
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class TypographyTest {
    @Test
    fun aFontIsReadPerBlockAndBadPartsAreDropped() {
        val design = InAppDesign.parse(
            JSONObject(
                """{"layout":"modal","pages":[{"blocks":[
                    {"type":"heading","text":"Hi","font":{"family":"Inter","weight":600,"size":22}},
                    {"type":"divider","font":{"size":22}},
                    {"type":"text","text":"x","font":{"size":200,"family":"a;b"}}]}]}""",
            ),
        )!!
        assertEquals(InAppFont("Inter", 600, 22), design.blockLayout(0, 0).font)
        assertNull(design.blockLayout(0, 1).font)
        assertNull(design.blockLayout(0, 2).font)
    }

    @Test
    fun anInboxMessageCarriesItsFonts() {
        val inbox = Inbox.parse("""{"messages":[{"id":"1","title":"T","style":{"title":{"weight":800}}}]}""")!!
        assertEquals(800, inbox.messages.single().titleFont?.weight)
        assertNull(inbox.messages.single().bodyFont)
    }

    @Test
    fun aViewIsSetAsAsked() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val view = TextView(activity).apply { setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f) }
        view.setInAppFont(InAppFont(family = "mono", size = 20, italic = true))
        assertEquals(20f * activity.resources.displayMetrics.scaledDensity, view.textSize, 0.5f)
        assertEquals(Typeface.ITALIC, view.typeface.style)
    }
}
