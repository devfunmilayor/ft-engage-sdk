package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ScreenTextTest {
    @Test fun screenTextIsTheSameOnEveryPlatform() {
        val cases = JSONObject(File("../../contracts/fixtures/conformance/screen_text.json").readText()).getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val out = if (c.isNull("out")) null else c.getString("out")
            assertEquals(c.getString("in"), out, screenText(c.getString("in")))
        }
    }

    @Test fun aLoneNameAndAnAddressNeverLeaveADeliveryScreen() {
        val sent = ScreenContent(
            title = "Chinedu",
            texts = listOf("12 Adeola Odeku Street, Victoria Island", "Delivery today"),
            buttons = listOf("Pay Ifeanyi", "Continue"),
            fields = listOf(ScreenField("Note for Folasade", true, "Emeka cannot receive this")),
            errors = listOf(ScreenError("field", "Emeka cannot receive this", "Note for Folasade")),
            dialog = "Send to Aisha?",
        ).normalised().props.toString()
        for (secret in listOf("Chinedu", "Adeola", "Odeku", "Victoria", "Ifeanyi", "Folasade", "Emeka", "Aisha")) assertFalse(sent, secret in sent)
        assertTrue(sent, "Delivery today" in sent && "Continue" in sent)
    }

    @Test fun tapsAndRageTapsSayHowBigTheWindowWas() {
        val t = FakeTransport()
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com/"), MemoryStorage(), t, { 1_796_000_000_000L }, java.util.concurrent.Executor { it.run() })
        e.screen("Checkout")
        repeat(3) { e.tap(0.5, 0.5, "Chinedu", vw = 1080, vh = 2400) }
        e.screen("Pay")
        e.tap(0.1, 0.1)
        e.flushNow()
        val rage = t.named("ui.rage_tap").single().getJSONObject("props")
        assertEquals(1080, rage.getInt("vw"))
        assertEquals(2400, rage.getInt("vh"))
        assertEquals("•••••••", rage.getString("label"))
        assertFalse(t.named("ui.tap").last().getJSONObject("props").has("vw"))
    }
}
