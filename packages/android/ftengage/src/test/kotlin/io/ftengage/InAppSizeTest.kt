package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

class InAppSizeTest {
    @Test fun conformance() {
        val cases = JSONArray(File("../../contracts/fixtures/conformance/in_app_size.json").readText())
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val w = c.getJSONObject("window")
            val got = InAppSize.parse(c.optJSONObject("size"))?.resolve(
                c.getString("layout"), w.getDouble("width"), w.getDouble("height"),
                w.optDouble("safeTop", 0.0), w.optDouble("safeBottom", 0.0), w.optDouble("safeLeft", 0.0), w.optDouble("safeRight", 0.0),
                w.optDouble("textScale", 1.0),
            )
            val expected = c.optJSONObject("expected")
            val name = c.getString("name")
            if (expected == null) {
                assertEquals(name, null, got)
                continue
            }
            fun int(k: String) = (expected.opt(k) as? Number)?.toInt()
            fun text(k: String) = expected.opt(k) as? String
            val want = FrameSize(
                int("width"), int("height"), int("maxWidth")!!, int("maxHeight")!!, int("margin")!!,
                int("radius"), int("padding"), text("position"), text("fit"), (expected.opt("aspect") as? Number)?.toDouble(),
            )
            assertEquals(name, want, got)
        }
    }

    @Test fun anOldDesignHasNoSize() {
        assertEquals(null, InAppSize.parse(JSONObject("{}")))
    }
}
