package io.ftengage

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File

@RunWith(RobolectricTestRunner::class)
class InAppElementSizeTest {
    @Test fun conformance() {
        val cases = JSONArray(File("../../contracts/fixtures/conformance/in_app_element_size.json").readText())
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val got = InAppBlockBox.parse(c.optJSONObject("box"))
                ?.resolve(c.getString("type"), c.getDouble("windowWidth"), c.getDouble("room"), c.getDouble("textScale"))
            val e = c.optJSONObject("expected")
            fun int(k: String) = (e?.opt(k) as? Number)?.toInt()
            val want = e?.let { ElementSize(int("width"), int("height"), e.opt("fit") as? String, int("gap")) }
            assertEquals(c.getString("name"), want, got)
        }
    }
}
