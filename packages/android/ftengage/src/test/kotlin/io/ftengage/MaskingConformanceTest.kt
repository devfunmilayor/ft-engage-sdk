package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

class MaskingConformanceTest {
    @Test fun maskingIsTheSameOnEveryPlatform() {
        val cases = JSONObject(File("../../contracts/fixtures/conformance/masking.json").readText()).getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val out = if (c.isNull("out")) null else c.getString("out")
            assertEquals(c.getString("in"), out, redactText(c.getString("in"), c.optInt("max", 120)))
        }
    }
}
