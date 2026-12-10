package io.ftengage

import android.content.Intent
import android.net.Uri
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.util.concurrent.Executor

class LinkServer : EngageTransport {
    var up = true
    var status = 200
    val opens = mutableListOf<JSONObject>()
    val installs = mutableListOf<JSONObject>()
    var openReply = """{"ok":true,"attributed":true,"deepLinkValue":{"route":"/cards/:id","params":{"id":"gold"},"source":"ig","campaign":"spring","link":"l1","deferred":false,"method":"click_id"}}"""
    var installReply = """{"confidence":"exact","deepLinkValue":{"route":"/cards/gold","params":{},"source":"ig","campaign":"spring","link":"l1","deferred":true,"method":"referrer"}}"""
    override fun post(url: String, headers: Map<String, String>, body: String): Int = 200
    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
        if (url.endsWith("/v1/graphql")) return 404 to ""
        if (!up) throw java.io.IOException("offline")
        return when {
            url.endsWith("/v1/attribution/open") -> { opens += JSONObject(body); status to openReply }
            url.endsWith("/v1/attribution/install") -> { installs += JSONObject(body); status to installReply }
            else -> 200 to "{}"
        }
    }
}

class DeepLinkTest {
    private var clock = 1_796_000_000_000L
    private val direct = Executor { it.run() }
    private val got = mutableListOf<EngageDeepLink>()

    private fun make(t: LinkServer, s: EngageStorage = MemoryStorage()): FtEngage {
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com/", appId = "wallet-android"), s, t, { clock }, direct)
        e.deepLinks.mainThread = { it.run() }
        return e
    }

    private fun registered(e: FtEngage) = e.flushNow(force = true)

    @Test fun aLinkIsReportedOnceAndDeliveredToTheHandler() {
        val t = LinkServer()
        val e = make(t)
        registered(e)
        e.onDeepLink { got += it }
        e.handleLink("https://go.acme.test/spring")
        e.handleLink("https://go.acme.test/spring")
        assertEquals(1, t.opens.size)
        assertEquals("https://go.acme.test/spring", t.opens[0].getString("url"))
        assertEquals(1, got.size)
        val link = got[0]
        assertEquals("/cards/:id", link.route)
        assertEquals(mapOf("id" to "gold"), link.params)
        assertEquals("ig", link.source)
        assertFalse(link.deferred)
        assertEquals("exact", link.confidence)
    }

    @Test fun onlyHttpsLinksAreHandled() {
        val t = LinkServer()
        val e = make(t)
        registered(e)
        listOf("myapp://cards/gold", "http://go.acme.test/x", "javascript:alert(1)", "file:///etc/passwd", "not a url").forEach { e.handleLink(it) }
        assertTrue(t.opens.isEmpty())
    }

    @Test fun aLinkThatArrivesBeforeTheHandlerWaitsForIt() {
        val t = LinkServer()
        val e = make(t)
        registered(e)
        e.handleLink("https://go.acme.test/early")
        assertTrue(got.isEmpty())
        e.onDeepLink { got += it }
        assertEquals(1, got.size)
        assertEquals("l1", got[0].link)
    }

    @Test fun anOfflineLinkIsKeptAndSentWithTheNextFlush() {
        val t = LinkServer()
        val s = MemoryStorage()
        val e = make(t, s)
        registered(e)
        e.onDeepLink { got += it }
        t.up = false
        e.handleLink("https://go.acme.test/offline")
        assertTrue(t.opens.isEmpty())
        assertNotNull(s.get("pending_link"))
        t.up = true
        e.flushNow(force = true)
        assertEquals(1, t.opens.size)
        assertNull(s.get("pending_link"))
        assertEquals(1, got.size)
    }

    @Test fun aPendingLinkSurvivesARestartAndIsDroppedAfterADay() {
        val t = LinkServer()
        val s = MemoryStorage()
        var e = make(t, s)
        registered(e)
        t.up = false
        e.handleLink("https://go.acme.test/restart")
        t.up = true
        e = make(t, s)
        e.flushNow(force = true)
        assertEquals("a new run sends what the last one could not", 1, t.opens.size)

        t.up = false
        e.handleLink("https://go.acme.test/stale")
        clock += 25 * 3_600_000L
        t.up = true
        e.flushNow(force = true)
        assertEquals("a link older than a day is dropped", 1, t.opens.size)
        assertNull(s.get("pending_link"))
    }

    @Test fun aDeliveredLinkIsNotRepeatedAfterARestart() {
        val t = LinkServer()
        val s = MemoryStorage()
        var e = make(t, s)
        registered(e)
        e.handleLink("https://go.acme.test/once")
        e = make(t, s)
        e.handleLink("https://go.acme.test/once")
        assertEquals(1, t.opens.size)
        clock += 20 * 60_000L
        e.handleLink("https://go.acme.test/once")
        assertEquals("opening the same link later is a new open", 2, t.opens.size)
    }

    @Test fun theDeferredLinkFromTheInstallReferrerIsDeliveredOnce() {
        val t = LinkServer()
        val s = MemoryStorage()
        val e = make(t, s)
        e.onDeepLink { got += it }
        e.reportInstallSource("utm_source=ig&ftclick=abc")
        e.flushNow(force = true)
        assertEquals(1, t.installs.size)
        assertEquals(1, got.size)
        assertTrue(got[0].deferred)
        assertEquals("/cards/gold", got[0].route)

        val again = make(t, s)
        again.onDeepLink { got += it }
        again.reportInstallSource("utm_source=ig&ftclick=abc")
        again.flushNow(force = true)
        assertEquals("only the first report asks and delivers", 1, t.installs.size)
        assertEquals(1, got.size)
    }

    @Test fun aReplyWithoutALinkDeliversNothing() {
        val t = LinkServer()
        t.installReply = """{"confidence":"exact","deepLinkValue":null}"""
        t.openReply = """{"ok":true,"deepLinkValue":null}"""
        val e = make(t)
        e.onDeepLink { got += it }
        e.reportInstallSource("utm_source=organic")
        e.flushNow(force = true)
        e.handleLink("https://go.acme.test/unknown")
        assertTrue(got.isEmpty())
    }

    @Test fun nothingIsReportedWithoutConsent() {
        val t = LinkServer()
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com/", requireConsent = true), MemoryStorage(), t, { clock }, direct)
        e.handleLink("https://go.acme.test/spring")
        e.flushNow(force = true)
        assertTrue(t.opens.isEmpty())
    }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class DeepLinkIntentTest {
    @Test fun anIntentForAWebLinkIsHandled() {
        val t = LinkServer()
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com/"), MemoryStorage(), t, { 1_796_000_000_000L }, Executor { it.run() })
        e.flushNow(force = true)
        assertTrue(e.handleIntent(Intent(Intent.ACTION_VIEW, Uri.parse("https://go.acme.test/intent"))))
        assertFalse(e.handleIntent(Intent(Intent.ACTION_MAIN)))
        assertFalse(e.handleIntent(null))
        assertEquals(1, t.opens.size)
        assertEquals("https://go.acme.test/intent", t.opens[0].getString("url"))
    }
}
