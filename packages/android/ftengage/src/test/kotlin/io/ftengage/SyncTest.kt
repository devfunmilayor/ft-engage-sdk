package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

/** Answers Sync like the server: every step sent succeeds, unless told to stop at events. */
class SyncServer : FakeTransport() {
    val inputs = mutableListOf<JSONObject>()
    val paths = mutableListOf<String>()
    var stopEvents: Int? = null

    override fun post(url: String, headers: Map<String, String>, body: String): Int {
        paths += url.substringAfter("example.com")
        return super.post(url, headers, body)
    }

    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
        if (!url.endsWith("/v1/graphql")) return post(url, headers, body) to ""
        paths += "/v1/graphql"
        val request = JSONObject(body)
        assertEquals("Sync.v1", request.getString("id"))
        assertFalse(request.has("query"))
        val input = request.getJSONObject("variables").getJSONObject("input")
        inputs += input
        val stop = if (input.has("events")) stopEvents else null
        val done = JSONObject()
            .put("register", input.has("register"))
            .put("logout", input.optBoolean("logout"))
            .put("identify", input.has("identify"))
            .put("consents", input.optJSONArray("consents")?.length() ?: 0)
            .put("issues", input.optJSONArray("issues")?.length() ?: 0)
            .put("events", input.has("events") && stop == null)
            .put("eventsStatus", if (!input.has("events")) 0 else stop ?: 200)
        val sync = JSONObject().put("done", done).put("stopped", if (stop == null) JSONObject.NULL else JSONObject().put("step", "events").put("status", stop))
        return 200 to JSONObject().put("data", JSONObject().put("sync", sync)).toString()
    }
}

class SyncTest {
    private var clock = 1_796_000_000_000L
    private val direct = Executor { it.run() }

    private fun make(t: FakeTransport) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com/", appVersion = "4.0.0"), MemoryStorage(), t, { clock }, direct)

    @Test fun aFlushIsOneSyncRequestWithRegistrationIdentityAndEvents() {
        val server = SyncServer()
        val e = make(server)
        e.identify("ada")
        e.track("transfer.sent")
        e.flushNow(force = true)
        assertTrue(server.paths.all { it == "/v1/graphql" })
        assertTrue(server.inputs.any { it.has("register") })
        assertTrue(server.inputs.any { it.has("identify") })
        assertTrue(server.inputs.any { it.has("events") })
        val count = server.inputs.size
        e.flushNow(force = true)
        assertEquals("nothing left to send", count, server.inputs.size)
    }

    @Test fun whenSyncStopsAtEventsTheyAreKeptAndEarlierStepsAreNotResent() {
        val server = SyncServer().apply { stopEvents = 429 }
        val e = make(server)
        e.track("cart.viewed")
        e.flushNow(force = true)
        server.stopEvents = null
        clock += 600_000
        e.flushNow(force = true)
        val last = server.inputs.last()
        assertNull(last.optJSONObject("register"))
        val names = last.getJSONObject("events").getJSONArray("events").let { a -> (0 until a.length()).map { a.getJSONObject(it).getString("name") } }
        assertTrue(names.contains("cart.viewed"))
    }

    @Test fun aServerWithoutSyncGetsTheRestCallsAndTheSdkStopsTrying() {
        val server = object : FakeTransport() {
            var graphql = 0
            override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
                if (url.endsWith("/v1/graphql")) { graphql += 1; return 404 to "" }
                return post(url, headers, body) to ""
            }
        }
        val e = make(server)
        e.track("app.opened")
        e.flushNow(force = true)
        e.track("cart.viewed")
        e.flushNow(force = true)
        assertEquals(1, server.graphql)
        assertEquals(listOf("app.opened", "cart.viewed"), server.events().map { it.getString("name") }.filter { it != "session.started" && it != "app.installed" })
    }
}
