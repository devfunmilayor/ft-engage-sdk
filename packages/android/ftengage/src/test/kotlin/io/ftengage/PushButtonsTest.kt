package io.ftengage

import android.app.NotificationManager
import android.content.Context
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File
import java.util.concurrent.Executor

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class PushButtonsTest {
    private fun strings(o: JSONObject): Map<String, String?> = o.keys().asSequence().associateWith { o.getString(it) }

    @Test fun buttonsReadTheSameOnEveryPlatform() {
        val cases = JSONObject(File("../../contracts/fixtures/conformance/push_buttons.json").readText()).getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val data = strings(c.getJSONObject("data"))
            val expected = c.getJSONArray("buttons")
            val got = pushButtons(data)
            assertEquals(c.getString("name"), expected.length(), got.size)
            got.forEachIndexed { j, b ->
                val e = expected.getJSONObject(j)
                assertEquals(e.getString("id"), b.id)
                assertEquals(e.getString("label"), b.label)
                assertEquals(if (e.isNull("link")) null else e.getString("link"), b.link)
            }
            val tapped = c.getJSONObject("tapped")
            for (key in tapped.keys()) assertEquals(key, if (tapped.isNull(key)) null else tapped.getString(key), pushTarget(data, key))
        }
    }

    @Test fun aButtonTapIsReportedWithTheButtonAndTheFlagIsRegistered() {
        val t = FakeTransport()
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com", pushButtons = true), MemoryStorage(), t, { 1_796_000_000_000L }, Executor { it.run() })
        val data = mapOf("stepId" to "s1", "deepLink" to "app://home", "buttons" to """[{"id":"pay","label":"Pay","link":"app://pay"}]""")
        assertEquals("app://pay", e.pushOpened(data, "pay"))
        e.flushNow(force = true)
        assertTrue(t.sent.last { it.first == "/v1/register" }.third.getBoolean("pushButtons"))
        assertEquals("pay", t.named("push.opened").single().getJSONObject("props").getString("button"))
    }

    @Test fun aDataPushIsDrawnWithItsButtons() {
        val context = RuntimeEnvironment.getApplication()
        val data = mapOf("stepId" to "s2", "title" to "Card ready", "body" to "Collect it", "buttons" to """[{"id":"pay","label":"Pay"},{"id":"later","label":"Later"}]""")
        assertFalse(FtEngagePush.show(context, mapOf("title" to "x"), android.R.drawable.ic_dialog_info))
        assertTrue(FtEngagePush.show(context, data, android.R.drawable.ic_dialog_info))
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val shown = shadowOf(manager).allNotifications.single()
        assertEquals(listOf("Pay", "Later"), shown.actions.map { it.title.toString() })
        assertEquals("Card ready", shown.extras.getString("android.title"))
    }
}
