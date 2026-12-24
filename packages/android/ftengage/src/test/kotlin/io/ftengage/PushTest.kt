package io.ftengage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class PushTest {
    private val direct = Executor { it.run() }

    private fun make(t: FakeTransport, s: MemoryStorage) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), s, t, { 1_796_000_000_000L }, direct)

    @Test fun pushIsKeptAndSentWithEveryRegistration() {
        val t = FakeTransport()
        val s = MemoryStorage()
        val e = make(t, s)
        e.setPush(PushStatus.GRANTED, "fcm_token_for_android_0001")
        val first = t.sent.last { it.first == "/v1/register" }.third
        assertEquals("granted", first.getString("pushStatus"))
        assertEquals("fcm_token_for_android_0001", first.getString("pushToken"))
        val again = FakeTransport()
        val restarted = make(again, s)
        restarted.flushNow(force = true)
        assertTrue(again.sent.none { it.first == "/v1/register" })
        restarted.forget()
        restarted.flushNow(force = true)
        assertEquals("granted", again.sent.last { it.first == "/v1/register" }.third.getString("pushStatus"))
        restarted.setPush(PushStatus.DENIED, "short")
        val denied = again.sent.last { it.first == "/v1/register" }.third
        assertEquals("denied", denied.getString("pushStatus"))
        assertFalse(denied.has("pushToken"))
    }

    @Test fun aCallWithoutATokenKeepsItUnlessDeniedAndItIsSentOnlyWhileGranted() {
        val t = FakeTransport()
        val e = make(t, MemoryStorage())
        val token = "fcm_token_for_android_0001"
        fun register() = t.sent.last { it.first == "/v1/register" }.third
        e.setPush(PushStatus.UNKNOWN, token)
        assertFalse(register().has("pushToken"))
        e.setPush(PushStatus.GRANTED)
        assertEquals(token, register().getString("pushToken"))
        e.setPush(PushStatus.GRANTED, "short")
        assertEquals(token, register().getString("pushToken"))
        e.setPush(PushStatus.DENIED)
        e.setPush(PushStatus.GRANTED)
        assertFalse(register().has("pushToken"))
    }

    @Test fun theAnswerToAPromptIsReportedOnceAndOnlyAfterAsking() {
        var reports = 0
        val answer = PermissionAnswer()
        answer.resumed()
        assertEquals(0, reports)
        answer.asked { reports++ }
        answer.resumed()
        answer.resumed()
        assertEquals(1, reports)
    }

    @Test fun receiptsAndOpensAreReportedOnceForOurSendsOnly() {
        val t = FakeTransport()
        val e = make(t, MemoryStorage())
        e.pushReceived(mapOf("stepId" to "step_1"))
        e.pushOpened(mapOf("stepId" to "step_1"))
        e.pushOpened(mapOf("stepId" to "step_1"))
        e.pushOpened(mapOf("stepId" to "step_2", "probe" to "1"))
        e.pushOpened(mapOf("other" to "x"))
        e.flushNow(force = true)
        assertEquals(listOf("step_1"), t.named("push.received").map { it.getJSONObject("props").getString("send") })
        assertEquals(1, t.named("push.opened").size)
        assertNull(pushSend(mapOf("stepId" to "a".repeat(65))))
    }
}
