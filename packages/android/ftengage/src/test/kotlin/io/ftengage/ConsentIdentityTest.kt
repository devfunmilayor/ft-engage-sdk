package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class ConsentIdentityTest {
    private val direct = Executor { it.run() }

    private fun make(t: FakeTransport, s: MemoryStorage = MemoryStorage(), requireConsent: Boolean = false) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com", requireConsent = requireConsent), s, t, { 1_796_000_000_000L }, direct)

    @Test fun nothingIsCollectedOrSentUntilConsentIsGranted() {
        val t = FakeTransport()
        val s = MemoryStorage()
        val e = make(t, s, requireConsent = true)
        e.track("app.opened")
        e.identify("ada", "ada@example.com")
        e.reportIssue(IssueKind.APP_ERROR)
        e.flushNow(force = true)
        assertTrue(t.sent.isEmpty())
        assertEquals(0, e.pending)
        assertFalse(e.canCollect)
        e.setConsent(true)
        e.track("app.opened")
        e.flushNow(force = true)
        assertEquals(listOf("/v1/register", "/v1/events"), t.sent.map { it.first }.distinct())
        assertEquals("granted", s.get("consent"))
    }

    @Test fun denyingClearsWhatWaitsAndForgetStartsAgain() {
        val t = FakeTransport().also { it.status = 503 }
        val s = MemoryStorage()
        val e = make(t, s, requireConsent = true)
        e.setConsent(true)
        e.track("a.one")
        assertTrue(e.pending > 0)
        e.setConsent(false)
        assertEquals(0, e.pending)
        assertEquals("denied", s.get("consent"))
        val before = e.installId
        e.forget()
        assertNotEquals(before, e.installId)
        assertNull(s.get("consent"))
        assertNull(s.get("user"))
    }

    @Test fun signedIdentityAndMarketingConsentAreSent() {
        val t = FakeTransport()
        val e = make(t)
        val hash = "3b6091dd64799d62421669844771a392cef1f198e280ccf908f29a389b757c6c"
        e.identify("user_1001", phone = "+2348012345678", userHash = hash, userHashExpiresAt = 1_798_761_600L, marketingConsent = mapOf("email" to true, "sms" to false, "fax" to true))
        val body = t.sent.first { it.first == "/v1/identify" }.third
        assertEquals(hash, body.getString("userHash"))
        assertEquals(1_798_761_600L, body.getLong("userHashExpiresAt"))
        assertEquals("+2348012345678", body.getString("phone"))
        val consent: JSONObject = body.getJSONObject("consent")
        assertEquals("granted", consent.getString("email"))
        assertEquals("denied", consent.getString("sms"))
        assertFalse(consent.has("fax"))
        e.identify("user_1001", userHash = "NOT-A-HASH", userHashExpiresAt = 5L)
        val second = t.sent.last { it.first == "/v1/identify" }.third
        assertFalse(second.has("userHash"))
    }
}
