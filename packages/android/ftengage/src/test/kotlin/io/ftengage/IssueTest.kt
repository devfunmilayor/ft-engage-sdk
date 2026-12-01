package io.ftengage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class IssueTest {
    private val direct = Executor { it.run() }

    private fun make(t: FakeTransport, s: EngageStorage = MemoryStorage()) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), s, t, { 1_796_000_000_000L }, direct)

    @Test fun aFailedSignInIsReportedAtOnceAndMasked() {
        val t = FakeTransport()
        val e = make(t)
        e.reportIssue(
            IssueKind.SIGN_IN_FAILED, code = "wrong_credentials", message = "No account for ada@example.com", screen = "SignInActivity",
            httpStatus = 401, requestId = "req_7f3a91", attemptedEmail = " ADA@example.com", attemptedPhone = "+234 801 234 5678", props = mapOf("method" to "email"),
        )
        val body = t.sent.first { it.first == "/v1/issues" }.third
        assertEquals("sign_in_failed", body.getString("kind"))
        assertEquals("No account for •••@•••", body.getString("message"))
        assertEquals("ada@example.com", body.getString("attemptedEmail"))
        assertEquals("+2348012345678", body.getString("attemptedPhone"))
        assertEquals(401, body.getInt("httpStatus"))
        assertTrue(Regex("^iss_[a-z0-9]{24}$").matches(body.getString("issueId")))
        assertEquals(0, e.pendingIssueCount)
    }

    @Test fun secretsAreRefusedAndBadContactsLeftOut() {
        val t = FakeTransport()
        val e = make(t)
        assertThrows(IllegalArgumentException::class.java) { e.reportIssue(IssueKind.SIGN_IN_FAILED, props = mapOf("password" to "x")) }
        assertThrows(IllegalArgumentException::class.java) { e.reportIssue(IssueKind.APP_ERROR, code = "Bad Code") }
        e.reportIssue(IssueKind.SIGN_IN_FAILED, attemptedEmail = "nope", attemptedPhone = "0801")
        val body = t.sent.first { it.first == "/v1/issues" }.third
        assertFalse(body.has("attemptedEmail"))
        assertFalse(body.has("attemptedPhone"))
    }

    @Test fun anUnsentIssueSurvivesARestartAndIsSentOnce() {
        val s = MemoryStorage()
        val offline = FakeTransport().also { it.status = 503 }
        val e = make(offline, s)
        e.reportIssue(IssueKind.PAYMENT_FAILED, code = "network")
        assertEquals(1, e.pendingIssueCount)
        val t = FakeTransport()
        val again = make(t, s)
        again.flushNow(force = true)
        again.flushNow(force = true)
        assertEquals(1, t.sent.count { it.first == "/v1/issues" })
    }
}
