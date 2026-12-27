package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class CalmTest {
    private val storage = MemoryStorage()
    private var now = 1_764_234_000_000L
    private var body: String? = null

    private fun message(id: String, essential: Boolean = false, event: String = "app.opened", direct: Boolean = false) =
        JSONObject().put("id", id).put("trigger", JSONObject().put("event", event)).put("layout", "modal").put("title", id).put("body", "b")
            .put("delaySeconds", 0).put("maxShows", 5).put("minHoursBetween", 0).put("essential", essential).put("direct", direct)

    private fun feed(calm: JSONObject, vararg messages: JSONObject) =
        JSONObject().put("messages", JSONArray(messages.toList())).put("calm", calm).toString()

    private class World(val engine: InAppEngine, val seen: MutableList<InAppMessage>, val gone: MutableList<String>) {
        fun open(event: String = "app.opened", screen: String? = null): InAppMessage? {
            val before = seen.size
            engine.onEvent(event, screen)
            return if (seen.size > before) seen.last() else null
        }

        fun see(m: InAppMessage) {
            engine.shown(m)
            engine.dismissed(m)
        }
    }

    private fun make(refresh: Boolean = false): World {
        val engine = InAppEngine(storage, { now })
        engine.fetcher = { body }
        val seen = mutableListOf<InAppMessage>()
        val gone = mutableListOf<String>()
        engine.subscribe { seen += it }
        engine.onWithdraw { gone += it.id }
        if (refresh) engine.refresh(force = true)
        return World(engine, seen, gone)
    }

    @Test fun theDailyLimitHoldsAcrossMessagesRestartsAndOffline() {
        body = feed(JSONObject().put("popupDailyCap", 2), message("a"), message("b"))
        val one = make(refresh = true)
        one.see(one.open()!!)
        one.see(one.open()!!)
        assertNull(one.open())
        body = null
        val later = make()
        assertNull(later.open())
        now += 25 * 3_600_000L
        assertNotNull(later.open())
    }

    @Test fun nothingShowsOnAMarkedScreenAndWhatIsUpComesDown() {
        body = feed(JSONObject().put("sensitiveScreens", JSONArray(listOf("otp"))), message("a"), message("reply", essential = true, direct = true))
        val one = make()
        one.engine.screenChanged("otp")
        one.engine.refresh(force = true)
        assertNull(one.open("app.opened", "otp"))
        one.engine.offerHelp("x", HelpText("t", "b"))
        assertEquals(0, one.seen.size)
        assertNotNull(one.open("app.opened", "home"))
        one.engine.screenChanged("otp")
        assertEquals(one.seen.map { it.id }, one.gone)
        one.engine.screenChanged("home")
        one.engine.sensitiveScreens = setOf("pin")
        assertNull(one.open("app.opened", "pin"))
    }

    @Test fun aFailedPaymentHoldsPromotionsOfflineUntilOneWorks() {
        body = feed(JSONObject().put("paymentHoldHours", 24), message("offer"), message("rescue", essential = true, event = "payment.failed"))
        val one = make(refresh = true)
        body = null
        val rescue = one.open("payment.failed")!!
        assertEquals("rescue", rescue.id)
        one.see(rescue)
        val later = make()
        assertNull(later.open())
        later.engine.onEvent("payment.succeeded", null)
        assertEquals("offer", later.open()?.id)
    }
}
