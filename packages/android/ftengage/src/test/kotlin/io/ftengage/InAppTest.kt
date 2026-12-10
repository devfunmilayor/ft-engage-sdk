package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File
import java.util.concurrent.Executor

class InAppTest {
    private val fixture = JSONObject(File("../../contracts/fixtures/conformance/in_app.json").readText())
    private val messages = fixture.getJSONObject("messages")
    private val start = 1_764_234_000_000L

    @Test fun conformance() {
        val cases = fixture.getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val name = c.getString("name")
            var now = start
            val feed = c.getJSONArray("feed").let { f -> JSONObject().put("messages", JSONArray((0 until f.length()).map { messages.get(f.getString(it)) })) }.toString()
            val engine = InAppEngine(MemoryStorage(), { now })
            engine.fetcher = { feed }
            val seen = mutableListOf<String>()
            val heldReports = mutableListOf<String>()
            engine.report = { event, props -> if (event == "inapp.held") heldReports += props.getValue("message") }
            engine.subscribe { seen += it.id }
            val byId = HashMap<String, InAppMessage>()
            val steps = c.getJSONArray("steps")
            for (k in 0 until steps.length()) {
                val step = steps.getJSONObject(k)
                val before = seen.size
                val heldBefore = heldReports.size
                val expect = if (step.isNull("expect")) null else step.optString("expect", null)
                when {
                    step.has("refresh") -> {
                        engine.refresh(force = true)
                        engine.messages.forEach { byId[it.id] = it }
                        assertEquals("$name: refresh", expect, if (seen.size > before) seen.last() else null)
                    }
                    step.has("event") -> {
                        engine.onEvent(step.getString("event"), step.optString("screen", null))
                        assertEquals("$name: ${step.getString("event")}", expect, if (seen.size > before) seen.last() else null)
                    }
                    step.has("shown") -> engine.shown(byId.getValue(step.getString("shown")))
                    step.has("clicked") -> engine.clicked(byId.getValue(step.getString("clicked")))
                    step.has("dismissed") -> engine.dismissed(byId.getValue(step.getString("dismissed")))
                    step.has("advanceHours") -> now += step.getInt("advanceHours") * 3_600_000L
                }
                val reported = heldReports.drop(heldBefore)
                assertEquals("$name: held reports at step $k", if (step.has("reportedHeld")) listOf(step.getString("reportedHeld")) else emptyList<String>(), reported)
            }
        }
    }

    @Test fun layouts() {
        val layouts = fixture.getJSONObject("layouts")
        for (id in layouts.keys()) {
            val want = layouts.getJSONObject(id)
            val m = InAppMessage.parse(messages.get(id))!!
            assertEquals(id, want.getString("position"), m.position.wire)
            val parts = want.getJSONArray("parts")
            assertEquals(id, (0 until parts.length()).map { parts.getString(it) }, m.parts.map { it.wire })
            assertEquals(id, want.optInt("designPages", 0), m.designPages)
        }
        assertNull(InAppMessage.parse(messages.get("broken")))
    }

    @Test fun theClientFetchesTheFeedAndReportsReactions() {
        val feed = JSONObject().put("messages", JSONArray(listOf(messages.get("welcome")))).toString()
        val reads = mutableListOf<String>()
        val t = object : FakeTransport() {
            override fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
                reads += url
                return 200 to feed
            }
        }
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage(), t, { start }, Executor { it.run() })
        e.inApp!!.refresh(force = true)
        assertEquals(listOf("https://api.example.com/v1/in-app?installId=${e.installId}"), reads)
        val offered = mutableListOf<InAppMessage>()
        e.inApp!!.subscribe { offered += it }
        e.track("app.opened")
        assertEquals("welcome", offered.single().id)
        e.inApp!!.shown(offered[0])
        e.inApp!!.clicked(offered[0])
        e.flushNow(force = true)
        assertEquals(1, t.named("inapp.shown").size)
        assertEquals(1, t.named("inapp.clicked").size)
    }
}
