package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

open class FakeTransport : EngageTransport {
    var status = 200
    val sent = mutableListOf<Triple<String, Map<String, String>, JSONObject>>()
    override fun post(url: String, headers: Map<String, String>, body: String): Int {
        sent += Triple(url.substringAfter("example.com"), headers, JSONObject(body))
        return status
    }
    /** A server without Sync, so these tests see the REST calls; SyncTest covers Sync. */
    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> =
        if (url.endsWith("/v1/graphql")) 404 to "" else post(url, headers, body) to ""
    override fun get(url: String, headers: Map<String, String>): Pair<Int, String> =
        if (url.endsWith("/v1/sdk/settings")) 200 to "{\"strictMasking\":false}" else 0 to ""
    fun events(): List<JSONObject> = sent.filter { it.first == "/v1/events" }.flatMap { s -> s.third.getJSONArray("events").let { a -> (0 until a.length()).map { a.getJSONObject(it) } } }
    fun named(n: String) = events().filter { it.getString("name") == n }
}

class FtEngageTest {
    private var clock = 1_796_000_000_000L
    private val direct = Executor { it.run() }

    private fun make(t: FakeTransport, s: EngageStorage = MemoryStorage()) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com/", appVersion = "4.0.0", appId = "examplewallet-android", appPackage = "com.examplewallet"), s, t, { clock }, direct)

    @Test fun registersTheAppIdAndFallsBackToThePackageName() {
        val named = FakeTransport()
        make(named).also { it.flushNow() }
        assertEquals("examplewallet-android", named.sent.first { it.first == "/v1/register" }.third.getString("appId"))
        val packageOnly = FakeTransport()
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com/", appPackage = "ng.example.wallet"), MemoryStorage(), packageOnly, { clock }, direct).also { it.flushNow() }
        assertEquals("ng.example.wallet", packageOnly.sent.first { it.first == "/v1/register" }.third.getString("appId"))
        val none = FakeTransport()
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com/", appPackage = "not a package!"), MemoryStorage(), none, { clock }, direct).also { it.flushNow() }
        assertFalse(none.sent.first { it.first == "/v1/register" }.third.has("appId"))
    }

    @Test fun masksLikeEveryOtherPlatform() {
        assertEquals("Send ₦••• to •••@•••, account ••••••••••, step 2", redactText("Send ₦5,000 to ada@example.com, account 0123456789, step 2"))
        assertNull(redactText("  "))
    }

    @Test fun refusesASecretKey() {
        assertThrows(IllegalArgumentException::class.java) { FtEngage(EngageConfig("sk_live_x", "https://x"), MemoryStorage(), FakeTransport()) }
    }

    @Test fun aDeclaredTaskIsSentAsItsOwnEventAndAnEmptyNameAsNothing() {
        val t = FakeTransport()
        val e = make(t)
        e.taskStarted(" renew_licence ")
        e.taskFinished("  ")
        e.flushNow()
        val sent = t.named("ft.task").single().getJSONObject("props")
        assertEquals("renew_licence", sent.getString("task"))
        assertEquals("started", sent.getString("state"))
    }

    @Test fun registersIdentifiesThenSendsEvents() {
        val t = FakeTransport()
        val e = make(t)
        e.identify("ada", "ada@example.com", mapOf("plan" to "gold", "balance" to 5))
        e.track("transfer.sent", mapOf("method" to "bank", "amount" to 100))
        e.track("Bad Name")
        e.flushNow()
        assertEquals(listOf("/v1/register", "/v1/identify", "/v1/events"), t.sent.map { it.first }.distinct())
        assertEquals("Bearer pk_test_android", t.sent[0].second["authorization"])
        assertEquals("examplewallet-android", t.sent[0].second["x-engage-app"])
        assertEquals("android", t.sent[0].third.getString("platform"))
        assertEquals("{\"plan\":\"gold\"}", t.sent.first { it.first == "/v1/identify" }.third.getJSONObject("traits").toString())
        val sent = t.named("transfer.sent").single()
        assertEquals("{\"method\":\"bank\"}", sent.getJSONObject("props").toString())
        assertEquals("ada", sent.getString("userId"))
        assertTrue(Regex("^evt_[a-z0-9]{24}$").matches(sent.getString("eventId")))
        assertTrue(t.named("Bad Name").isEmpty())
    }

    @Test fun sendsRevenueBesideThePropsInTheSmallestUnit() {
        val t = FakeTransport()
        val s = MemoryStorage()
        t.status = 503
        make(t, s).also {
            it.track("purchase.completed", mapOf("sku" to "data-5gb"), Revenue(250_000, "NGN"))
            it.track("purchase.viewed", mapOf("sku" to "data-5gb"))
            it.flushNow()
        }
        t.status = 200
        t.sent.clear()
        make(t, s).flushNow()
        val sent = t.named("purchase.completed").single()
        assertEquals(250_000L, sent.getJSONObject("revenue").getLong("amount"))
        assertEquals("NGN", sent.getJSONObject("revenue").getString("currency"))
        assertEquals("{\"sku\":\"data-5gb\"}", sent.getJSONObject("props").toString())
        assertFalse(t.named("purchase.viewed").single().has("revenue"))
    }

    @Test fun refusesMoneyThatIsOutOfRangeOrACurrencyThatIsNotACode() {
        Revenue(0, "NGN")
        Revenue(1_000_000_000_000L, "USD")
        for (amount in listOf(-1L, 1_000_000_000_001L)) assertThrows(IllegalArgumentException::class.java) { Revenue(amount, "NGN") }
        for (code in listOf("ngn", "NG", "NGNN", "NGN\n", "naira", "ÄGN")) assertThrows(IllegalArgumentException::class.java) { Revenue(1, code) }
    }

    @Test fun keepsEventsOnFailureAndSurvivesRestart() {
        val t = FakeTransport()
        val s = MemoryStorage()
        val e = make(t, s)
        e.flushNow()
        t.status = 503
        e.track("a.one")
        e.flushNow()
        assertEquals("session.started, app.opened and the event", 3, e.pending)
        val again = make(FakeTransport(), s)
        assertEquals(3, again.pending)
        assertEquals(e.installId, again.installId)
    }

    @Test fun screensContentErrorsAndRageTaps() {
        val t = FakeTransport()
        val e = make(t)
        e.screen("TopUpActivity")
        val page = ScreenContent("Top up", listOf("Wallet balance ₦12,500.00"), listOf("Continue"), listOf(ScreenField("Amount", false, "Enter at least ₦100")), listOf(ScreenError("field", "Enter at least ₦100", "Amount")))
        e.content(page)
        e.content(page)
        repeat(3) { e.tap(0.5, 0.9, "Continue") }
        e.flushNow()
        val changed = t.named("screen.changed").single().getJSONObject("props")
        assertEquals("Wallet balance ₦•••", changed.getString("texts"))
        assertEquals("Amount (empty, error)", changed.getString("fields"))
        assertEquals("Enter at least ₦•••", t.named("ui.error_shown").single().getJSONObject("props").getString("message"))
        assertEquals(1, t.named("ui.rage_tap").size)
        assertEquals("TopUpActivity", t.named("screen.viewed").single().getString("screen"))
    }

    @Test fun errorsCarryAppFramesAndTheTrailOnceAMinute() {
        val t = FakeTransport()
        val e = make(t)
        e.screen("Send")
        e.tap(0.1, 0.1, "Send")
        val err = IllegalStateException("Card 4111111111111111 declined").apply {
            stackTrace = arrayOf(StackTraceElement("com.examplewallet.send.SendViewModel", "submit", "SendViewModel.kt", 42), StackTraceElement("android.view.View", "performClick", "View.java", 1))
        }
        e.error(err)
        e.error(err)
        clock += 61_000
        e.error(err, fatal = true)
        e.flushNow()
        val errors = t.named("app.error").map { it.getJSONObject("props") }
        assertEquals(2, errors.size)
        assertEquals("Card •••••••••••••••• declined", errors[0].getString("message"))
        assertEquals("SendViewModel.submit (SendViewModel.kt:42)", errors[0].getString("frames"))
        assertEquals("Send > tap Send", errors[0].getString("trail"))
        assertTrue(errors[1].getBoolean("fatal"))
    }

    @Test fun aCrashIsSavedAndSentOnTheNextLaunch() {
        val s = MemoryStorage()
        make(FakeTransport(), s).recordCrash(RuntimeException("boom"))
        val t = FakeTransport()
        make(t, s).flushNow()
        val crash = t.named("app.error").single().getJSONObject("props")
        assertEquals("crash", crash.getString("source"))
        assertTrue(crash.getBoolean("fatal"))
        assertNull(s.get("crash"))
    }

    @Test fun linksReportWhereTheyCameFromOnce() {
        assertEquals("meta", readLink("examplewallet://open?utm_source=meta&fbclid=Ab1")?.clickIdType)
        assertNull(readLink("examplewallet://plain"))
        val t = FakeTransport()
        val e = make(t)
        e.openedFrom("examplewallet://open?utm_source=tiktok&ttclid=T9")
        e.openedFrom("examplewallet://open?utm_source=tiktok&ttclid=T10")
        e.flushNow()
        assertEquals(1, t.sent.count { it.first == "/v1/attribution/install" })
        val props = t.named("link.opened")[0].getJSONObject("props")
        assertEquals("tiktok", props.getString("source"))
        assertEquals("paid", props.getString("medium"))
        assertNotEquals(JSONArray().length(), t.named("link.opened").size)
    }

    @Test fun installSourceIsReportedOnceAfterRegisteringAndSurvivesNoNetwork() {
        val t = FakeTransport()
        val s = MemoryStorage()
        val e = make(t, s)
        assertTrue(e.needsInstallSource)
        e.reportInstallSource("utm_source=google-play&utm_medium=organic")
        assertTrue(!e.needsInstallSource)
        e.flushNow()
        val sent = t.sent.filter { it.first == "/v1/attribution/install" }
        assertEquals(1, sent.size)
        assertEquals("utm_source=google-play&utm_medium=organic", sent[0].third.getString("referrer"))
        assertTrue(sent[0].third.getString("installId").isNotEmpty())
        assertTrue(t.sent.indexOfFirst { it.first == "/v1/register" } < t.sent.indexOfFirst { it.first == "/v1/attribution/install" })
        e.reportInstallSource("again")
        e.flushNow(force = true)
        assertEquals(1, t.sent.count { it.first == "/v1/attribution/install" })

        val offline = FakeTransport().apply { status = 503 }
        val kept = MemoryStorage()
        make(offline, kept).apply { reportInstallSource(null, "apple-token-1") }.flushNow()
        val online = FakeTransport()
        make(online, kept).flushNow(force = true)
        assertEquals("apple-token-1", online.sent.single { it.first == "/v1/attribution/install" }.third.getString("appleToken"))
        val again = make(online, kept)
        again.flushNow(force = true)
        assertEquals("waits 30 seconds before asking again", 1, online.sent.count { it.first == "/v1/attribution/install" })
        clock += 31_000
        again.flushNow(force = true)
        clock += 31_000
        again.flushNow(force = true)
        clock += 31_000
        again.flushNow(force = true)
        assertEquals("an Apple token is tried 3 times at most", 3, online.sent.count { it.first == "/v1/attribution/install" })
        assertTrue(!online.sent.last { it.first == "/v1/attribution/install" }.third.has("tries"))
    }
}
