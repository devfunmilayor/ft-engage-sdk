package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class SlotTest {
    private var clock = 1_796_000_000_000L
    private val reports = mutableListOf<Pair<String, Map<String, String>>>()
    private val offered = mutableListOf<String>()

    /** A server that keeps every request, for the reports. */
    private class Server : EngageTransport {
        var status = 200
        val posts = mutableListOf<Pair<String, JSONObject>>()
        val reads = mutableListOf<String>()
        override fun post(url: String, headers: Map<String, String>, body: String) = exchange(url, headers, body).first
        override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
            val path = url.substringAfter("example.com")
            posts += path to JSONObject(body)
            if (path == "/v1/app-look" || path == "/v1/slots") return status to "{}"
            return if (path == "/v1/graphql") 404 to "" else 200 to "{}"
        }
        override fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
            reads += url
            return 200 to """{"messages":[]}"""
        }
        fun bodies(path: String) = posts.filter { it.first == path }.map { it.second }
        val feeds get() = reads.filter { "/v1/in-app" in it }
    }

    private fun slot(id: String, priority: Int = 50, layout: String = "banner", holdout: Boolean = false) = JSONObject(
        """{"id":"$id","trigger":{"event":"app.opened"},"layout":"modal","title":"t","body":"b","slot":"home_top","priority":$priority,"direct":true,"holdout":$holdout,
            "design":{"layout":"$layout","adapt":1,"pages":[{"blocks":[{"type":"heading","text":"Hi"}]}]}}""",
    )

    private fun engine(storage: EngageStorage, vararg messages: JSONObject): InAppEngine {
        val e = InAppEngine(storage, { clock })
        e.report = { n, p -> reports += n to p }
        e.fetcher = { JSONObject().put("messages", JSONArray(messages.toList())).toString() }
        e.subscribe { offered += it.id }
        e.refresh(force = true)
        return e
    }

    @Test fun slotMessagesNeverShowOverTheApp() {
        val e = engine(MemoryStorage(), slot("a"))
        e.onEvent("app.opened", null)
        assertEquals(emptyList<String>(), offered)
        assertEquals("a", e.slotMessage("home_top")?.id)
        assertNull(e.slotMessage("other"))
    }

    @Test fun theHighestPriorityFillsTheSlotAndClosingPassesItOn() {
        val storage = MemoryStorage()
        val e = engine(storage, slot("low", 10), slot("held", 90, holdout = true), slot("top", 80), slot("modal", 99, layout = "modal"))
        assertEquals("top", e.slotMessage("home_top")?.id)
        val top = e.slotMessage("home_top")!!
        assertEquals("held back once, and a modal never fills a slot", listOf("inapp.held"), reports.map { it.first })
        e.session = "s1"
        e.slotShown(top)
        e.slotShown(top)
        e.session = "s2"
        e.slotShown(top)
        assertEquals("once per session", listOf(mapOf("message" to "top"), mapOf("message" to "top")), reports.filter { it.first == "inapp.shown" }.map { it.second })
        e.slotClosed(top)
        assertEquals("inapp.dismissed", reports.last().first)
        assertEquals("low", e.slotMessage("home_top")?.id)
        val again = InAppEngine(storage, { clock })
        assertEquals("cached first, and a closed one stays closed", "low", again.slotMessage("home_top")?.id)
        again.consented = false
        assertNull(again.slotMessage("home_top"))
    }

    private fun make(server: Server, storage: EngageStorage = MemoryStorage(), share: Boolean = true, consent: Boolean = false) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com/", appVersion = "3.0.0", requireConsent = consent, shareDesign = share), storage, server, { clock }, Executor { it.run() })

    @Test fun theFeedSaysWhatIsDrawnOnlyOnceSomethingDrawsIt() {
        val server = Server()
        val storage = MemoryStorage()
        val engage = make(server, storage)
        engage.fetchInApp()
        assertFalse("renderer" in server.feeds.last())
        assertTrue(engage.drawsInApp())
        assertFalse(engage.drawsInApp())
        engage.fetchInApp()
        assertTrue(server.feeds.last().endsWith("&renderer=2"))
        make(server, storage).fetchInApp()
        assertTrue("kept", server.feeds.last().endsWith("&renderer=2"))
    }

    @Test fun theAppLookIsSentWhenItChangesAtMostOnceADay() {
        val server = Server()
        val engage = make(server)
        val look = EngageAppLook(light = mapOf("primary" to "#0B7A5A"), baseSize = 14.0, buttonHeight = 48.0, sources = mapOf("primary" to "auto"))
        assertTrue(engage.reportAppLook(look))
        val sent = server.bodies("/v1/app-look").single()
        assertEquals(setOf("v", "installId", "platform", "sdk", "sdkVersion", "appVersion", "build", "schemes", "type", "button", "sources"), sent.keys().asSequence().toSet())
        assertEquals("android", sent.getString("sdk"))
        assertFalse(engage.reportAppLook(look))
        val night = EngageAppLook(dark = mapOf("primary" to "#7BD8C0"))
        assertFalse("within the day", engage.reportAppLook(night))
        clock += 90_000_000
        assertTrue(engage.reportAppLook(night))
        val schemes = server.bodies("/v1/app-look")[1].getJSONObject("schemes")
        assertEquals("the last light scheme goes along", "#0B7A5A", schemes.getJSONObject("light").getString("primary"))
        assertEquals("#7BD8C0", schemes.getJSONObject("dark").getString("primary"))
    }

    @Test fun nothingIsReportedWhenTurnedOffOrWithoutConsentAndAnOldServerIsLeftAlone() {
        val server = Server()
        val look = EngageAppLook(light = mapOf("primary" to "#000000"))
        assertFalse(make(server, share = false).reportAppLook(look))
        val waiting = make(server, consent = true)
        assertFalse(waiting.reportAppLook(look))
        waiting.later = { _, work -> work() }
        waiting.slotSeen("home_top")
        assertEquals(0, server.bodies("/v1/app-look").size + server.bodies("/v1/slots").size)
        server.status = 404
        val old = make(server)
        old.reportAppLook(look)
        clock += 90_000_000
        old.reportAppLook(EngageAppLook(light = mapOf("primary" to "#111111")))
        assertEquals("stopped until the next version", 1, server.bodies("/v1/app-look").size)
    }

    @Test fun slotsThatAppearTogetherAreReportedOnce() {
        val server = Server()
        val engage = make(server)
        val waiting = mutableListOf<() -> Unit>()
        engage.later = { _, work -> waiting += work }
        engage.slotSeen("home_top", screen = "home", width = 361, height = 90)
        engage.slotSeen("offers")
        engage.slotSeen("Not An Id")
        assertEquals(1, waiting.size)
        waiting.removeAt(0)()
        val body = server.bodies("/v1/slots").single()
        val slots = body.getJSONArray("slots")
        assertEquals(listOf("home_top", "offers"), (0 until slots.length()).map { slots.getJSONObject(it).getString("id") })
        assertEquals(361, slots.getJSONObject(0).getInt("width"))
        assertEquals("home", slots.getJSONObject(0).getString("screen"))
        assertEquals(setOf("v", "installId", "platform", "sdk", "sdkVersion", "appVersion", "build", "slots"), body.keys().asSequence().toSet())
        engage.slotSeen("offers")
        waiting.removeAt(0)()
        assertEquals(1, server.bodies("/v1/slots").size)
    }
}
