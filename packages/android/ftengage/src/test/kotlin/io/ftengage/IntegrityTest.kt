package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File
import java.util.concurrent.Executor

class IntegrityServer(private val serverRisk: Int) : FakeTransport() {
    val reports = mutableListOf<JSONObject>()
    override fun get(url: String, headers: Map<String, String>): Pair<Int, String> =
        if (url.contains("/v1/integrity/challenge")) 200 to JSONObject().put("nonce", "N".repeat(43)).toString() else 404 to ""
    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
        reports += JSONObject(body)
        return 200 to JSONObject().put("risk", serverRisk).put("verified", true).toString()
    }
}

class IntegrityTest {
    private var clock = 1_796_000_000_000L
    private val direct = Executor { it.run() }

    @Test fun riskAndBandsMatchTheSharedCases() {
        val cases = JSONObject(File("../../contracts/fixtures/conformance/integrity.json").readText()).getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val checks = c.getJSONArray("checks").let { a -> List(a.length()) { a.getString(it) } }
            assertEquals(c.getInt("risk"), riskOf(checks))
            assertEquals(c.getString("band"), bandOf(c.getInt("risk")))
        }
    }

    @Test fun reportsWithTheAttestationOnceADayAndAnEventWhenTheBandChanges() {
        val t = IntegrityServer(60)
        val engage = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage(), t, { clock }, direct)
        engage.integrityChecks = { listOf("root", "debugger") }
        engage.integrityToken = TokenProvider { nonce -> JSONObject().put("kind", "play_integrity").put("value", "token-for-$nonce") }
        assertEquals(IntegrityResult(60, "high", listOf("root", "debugger"), true), engage.checkIntegrity())
        val report = t.reports.single()
        assertEquals("N".repeat(43), report.getString("nonce"))
        assertEquals(60, report.getInt("risk"))
        assertEquals("token-for-${"N".repeat(43)}", report.getJSONObject("token").getString("value"))
        assertNull("once a day", engage.checkIntegrity())
        clock += 86_400_001
        engage.checkIntegrity()
        engage.flush(force = true)
        val events = t.named("app.integrity")
        assertEquals(1, events.size)
        assertEquals("root,debugger", events[0].getJSONObject("props").getString("checks"))
    }

    @Test fun nothingWithoutConsent() {
        val t = IntegrityServer(0)
        val engage = FtEngage(EngageConfig("pk_test_android", "https://api.example.com", requireConsent = true), MemoryStorage(), t, { clock }, direct)
        assertNull(engage.checkIntegrity(force = true))
        assertEquals(0, t.reports.size)
    }
}
