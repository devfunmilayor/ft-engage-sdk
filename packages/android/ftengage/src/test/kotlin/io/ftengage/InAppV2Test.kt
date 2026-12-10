package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.concurrent.Executor

class InAppV2Test {
    private val direct = Executor { it.run() }
    private fun design(name: String) = JSONObject(File("../../contracts/fixtures/valid/inappdesign_$name.json").readText())

    private fun host(handler: ((EngageAction) -> Boolean)? = null, log: MutableList<String> = mutableListOf()) = ActionHost(
        handler,
        open = { log += "open:$it" },
        page = { log += "page:$it" },
        copy = { log += "copy:$it" },
        track = { log += "track:$it" },
        pushPermission = { log += "push" },
    ) to log

    @Test fun everyValidDesignFixtureIsReadAndEveryInvalidOneIsRefused() {
        for (name in listOf("modal", "carousel", "image_hotspots", "custom", "banner")) assertNotNull(name, InAppDesign.parse(design(name)))
        assertEquals(3, InAppDesign.parse(design("carousel"))!!.pages.size)
        assertEquals("image", InAppDesign.parse(design("image_hotspots"))!!.layout)
        assertEquals(mapOf("kind" to "survey", "questions" to listOf("How are we doing?")), InAppDesign.parse(design("custom"))!!.custom)
        val bad = File("../../contracts/fixtures/invalid").listFiles()!!.filter { it.name.startsWith("inappdesign_") }
        assertTrue(bad.size >= 8)
        for (f in bad) {
            val d = InAppDesign.parse(JSONObject(f.readText()))
            // A design the server would refuse may still reach a device from a newer server; it must never crash and
            // must never carry an action or picture the SDK does not trust.
            if (d != null) for (page in d.pages) for (b in page) {
                if (b is DesignBlock.Image) assertTrue(f.name, b.url.startsWith("https://"))
                if (b is DesignBlock.Button) assertTrue(f.name, b.actions.isNotEmpty())
            }
        }
        assertNull(InAppDesign.parse(design("modal").put("pages", JSONArray())))
        assertNull(InAppDesign.parse(null))
    }

    @Test fun actionsAreReadWithTheirParametersAndUnsafeOnesAreDropped() {
        val a = EngageAction.parseAll(JSONArray("""[
          {"type":"openScreen","route":"/cards/:id","params":{"id":"gold"}},
          {"type":"openUrl","url":"https://example.com/a"},
          {"type":"deepLink","url":"myapp://topup"},
          {"type":"openUrl","url":"javascript:alert(1)"},
          {"type":"deepLink","url":"data:text/html;base64,AAAA"},
          {"type":"track","event":"Bad Event"},
          {"type":"track","event":"gold.tapped"},
          {"type":"copy","value":"GOLD25"},
          {"type":"page","page":2},
          {"type":"close"},{"type":"pushPermission"},{"type":"openChat"},{"type":"teleport"}
        ]"""))
        assertEquals(
            listOf(
                EngageAction.OpenScreen("/cards/:id", mapOf("id" to "gold")), EngageAction.OpenUrl("https://example.com/a"), EngageAction.DeepLink("myapp://topup"),
                EngageAction.Track("gold.tapped"), EngageAction.Copy("GOLD25"), EngageAction.Page(2), EngageAction.Close, EngageAction.PushPermission, EngageAction.OpenChat,
            ),
            a,
        )
    }

    @Test fun theAppsHandlerSeesEveryActionFirstAndTheSdkDoesTheRest() {
        val seen = mutableListOf<EngageAction>()
        val (h, log) = host(handler = { seen += it; it is EngageAction.OpenScreen || it is EngageAction.DeepLink })
        val outcome = runActions(
            listOf(EngageAction.Track("gold.tapped"), EngageAction.OpenScreen("/cards/gold"), EngageAction.DeepLink("myapp://topup"), EngageAction.OpenUrl("https://example.com")), h,
        )
        assertEquals(4, seen.size)
        assertEquals(listOf("track:gold.tapped", "open:https://example.com"), log)
        assertEquals("handled links are not opened again", Outcome.CLOSE, outcome)
    }

    @Test fun withoutAHandlerLinksOpenButScreensAndChatAreLeftToTheApp() {
        val (h, log) = host()
        assertEquals(Outcome.CLOSE, runActions(listOf(EngageAction.OpenUrl("https://example.com/a")), h))
        assertEquals(Outcome.CLOSE, runActions(listOf(EngageAction.DeepLink("myapp://x")), h))
        assertEquals(Outcome.CLOSE, runActions(listOf(EngageAction.OpenScreen("/cards"), EngageAction.OpenChat), h))
        assertEquals(listOf("open:https://example.com/a", "open:myapp://x"), log)
        assertEquals(Outcome.STAY, runActions(listOf(EngageAction.Page(1), EngageAction.Copy("X"), EngageAction.PushPermission), h))
        assertEquals(listOf("open:https://example.com/a", "open:myapp://x", "page:1", "copy:X", "push"), log)
        assertEquals(Outcome.CLOSE, runActions(listOf(EngageAction.Copy("Y"), EngageAction.Close), h))
        assertEquals("a script address is never opened, even if it got this far", listOf<String>(), host().let { (hh, l) -> runActions(listOf(EngageAction.OpenUrl("javascript:alert(1)")), hh); l })
    }

    @Test fun aHandlerThatThrowsDoesNotBreakTheMessage() {
        val (h, log) = host(handler = { error("boom") })
        assertEquals(Outcome.CLOSE, runActions(listOf(EngageAction.DeepLink("myapp://x")), h))
        assertEquals(listOf("open:myapp://x"), log)
    }

    @Test fun aButtonThatOnlyClosesIsADismissalAndAPlainCardsLinkIsAnAction() {
        assertTrue(dismissOnly(listOf(EngageAction.Close)))
        assertFalse(dismissOnly(listOf(EngageAction.Close, EngageAction.Track("a.b"))))
        assertFalse(dismissOnly(emptyList()))
        assertEquals(listOf(EngageAction.DeepLink("myapp://profile/photo")), plainActions("myapp://profile/photo"))
        assertEquals(emptyList<EngageAction>(), plainActions("javascript:alert(1)"))
        assertEquals(emptyList<EngageAction>(), plainActions(null))
    }

    @Test fun priorityDecidesBeforeRecencyAndAHoldoutIsReportedOnceAndNeverShown() {
        val msgs = JSONArray()
        fun add(id: String, priority: Int, updated: String, holdout: Boolean = false) = msgs.put(
            JSONObject("""{"id":"$id","trigger":{"event":"promo"},"layout":"modal","title":"t","body":"b","delaySeconds":0,"maxShows":1,"minHoursBetween":0,"priority":$priority,"holdout":$holdout,"updatedAt":"$updated"}"""),
        )
        add("old-urgent", 90, "2026-01-01T00:00:00.000Z")
        add("new-normal", 50, "2026-06-01T00:00:00.000Z")
        add("held", 99, "2026-02-01T00:00:00.000Z", holdout = true)
        val engine = InAppEngine(MemoryStorage(), { 1_800_000_000_000L })
        engine.fetcher = { JSONObject().put("messages", msgs).toString() }
        val held = mutableListOf<String>()
        engine.report = { n, p -> if (n == "inapp.held") held += p.getValue("message") }
        val seen = mutableListOf<String>()
        engine.subscribe { seen += it.id }
        engine.refresh(force = true)
        engine.onEvent("promo", null)
        assertEquals(listOf("old-urgent"), seen)
        assertEquals(listOf("held"), held)
        engine.dismissed(engine.messages.first { it.id == "old-urgent" })
        engine.onEvent("promo", null)
        assertEquals("a held message is reported once", listOf("held"), held)
    }

    @Test fun theHeldListSurvivesARestart() {
        val storage = MemoryStorage()
        val feed = JSONObject().put("messages", JSONArray().put(JSONObject("""{"id":"h","trigger":{"event":"e"},"layout":"modal","title":"t","body":"b","holdout":true}"""))).toString()
        fun make(): Pair<InAppEngine, MutableList<String>> {
            val e = InAppEngine(storage, { 1_800_000_000_000L })
            e.fetcher = { feed }
            val held = mutableListOf<String>()
            e.report = { n, p -> if (n == "inapp.held") held += p.getValue("message") }
            e.subscribe { }
            e.refresh(force = true)
            return e to held
        }
        val (a, heldA) = make()
        a.onEvent("e", null)
        val (b, heldB) = make()
        b.onEvent("e", null)
        assertEquals(listOf("h"), heldA)
        assertEquals(emptyList<String>(), heldB)
    }

    @Test fun anOldServersPlainCardIsStillReadWithoutADesign() {
        val m = InAppMessage.parse(JSONObject("""{"id":"x","trigger":{"event":"app.opened"},"layout":"banner","title":"t","body":"b","delaySeconds":0,"maxShows":1,"minHoursBetween":0}"""))!!
        assertNull(m.design)
        assertEquals(50, m.priority)
        assertFalse(m.holdout)
        assertEquals(0, m.designPages)
    }

    private fun make(t: FakeTransport, clock: () -> Long = { 1_796_000_000_000L }, requireConsent: Boolean = false) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com", requireConsent = requireConsent), MemoryStorage(), t, clock, direct)

    @Test fun everySessionReportsAppOpenedOnceEvenWhenTheAppTracksItToo() {
        var now = 1_796_000_000_000L
        val t = FakeTransport()
        val e = make(t, { now })
        e.screen("HomeActivity")
        e.track("app.opened")
        e.flushNow(force = true)
        assertEquals(listOf("session.started", "app.opened"), t.events().map { it.getString("name") }.filter { it == "session.started" || it == "app.opened" })
        now += e.config.sessionTimeoutMs + 1000
        e.screen("SettingsActivity")
        e.flushNow(force = true)
        assertEquals("a new session reports it again", 2, t.named("app.opened").size)
        assertEquals(t.named("session.started").map { it.getJSONObject("props").getString("sid") }, t.named("app.opened").map { it.getJSONObject("props").getString("sid") })
    }

    @Test fun appOpenedIsNotReportedUntilConsentIsGrantedAndThenTheAppsOwnIsKept() {
        val t = FakeTransport()
        val e = make(t, requireConsent = true)
        e.track("app.opened")
        e.setConsent(true)
        e.track("app.opened")
        e.flushNow(force = true)
        assertEquals(1, t.named("app.opened").size)
    }

    @Test fun anAppOpenedMessageIsOfferedWhenTheSessionStarts() {
        val feed = JSONObject().put("messages", JSONArray().put(JSONObject("""{"id":"hello","trigger":{"event":"app.opened"},"layout":"modal","title":"Hi","body":"Welcome","delaySeconds":0,"maxShows":1,"minHoursBetween":0}"""))).toString()
        val t = object : FakeTransport() {
            override fun get(url: String, headers: Map<String, String>): Pair<Int, String> = 200 to feed
        }
        val e = make(t)
        e.inApp!!.refresh(force = true)
        val offered = mutableListOf<String>()
        e.inApp!!.subscribe { offered += it.id }
        e.screen("HomeActivity")
        assertEquals(listOf("hello"), offered)
    }

    @Test fun registerScreensSendsValidRoutesOncePerRunAndAgainWhenTheListChanges() {
        val t = FakeTransport()
        val e = make(t)
        val list = listOf(EngageScreen("/cards", "Cards"), EngageScreen("/transfer/:id", " Transfer "), EngageScreen("cards", "No slash"), EngageScreen("/x", ""), EngageScreen("/cards", "Duplicate"))
        e.registerScreens(list)
        e.registerScreens(list)
        val posts = t.sent.filter { it.first == "/v1/app/routes" }
        assertEquals(1, posts.size)
        assertEquals("Bearer pk_test_android", posts[0].second["authorization"])
        val routes = posts[0].third.getJSONArray("routes")
        assertEquals(listOf("/cards" to "Cards", "/transfer/:id" to "Transfer"), (0 until routes.length()).map { routes.getJSONObject(it).let { r -> r.getString("route") to r.getString("name") } })
        e.registerScreens(list + EngageScreen("/profile", "Profile"))
        assertEquals(2, t.sent.count { it.first == "/v1/app/routes" })
        e.registerScreens(emptyList())
        assertEquals(2, t.sent.count { it.first == "/v1/app/routes" })
    }

    @Test fun aFailedRegistrationIsTriedAgainAndNeverThrows() {
        val t = FakeTransport().also { it.status = 503 }
        val e = make(t)
        e.registerScreens(listOf(EngageScreen("/cards", "Cards")))
        t.status = 200
        e.registerScreens(listOf(EngageScreen("/cards", "Cards")))
        assertEquals(2, t.sent.count { it.first == "/v1/app/routes" })
        e.registerScreens(listOf(EngageScreen("/cards", "Cards")))
        assertEquals(2, t.sent.count { it.first == "/v1/app/routes" })
    }
}
