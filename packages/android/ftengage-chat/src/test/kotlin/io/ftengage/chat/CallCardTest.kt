package io.ftengage.chat

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CallCardTest {
    private fun call(status: String, by: String, reason: String? = null) = ChatMeta(event = "call", by = by, callStatus = status, callReason = reason)

    @Test fun readsFromTheCustomerSide() {
        assertEquals("Voice call", call("ended", "agent", "completed").callTitle)
        assertEquals("Missed call", call("missed", "agent", "no_answer").callTitle)
        assertEquals("Call not answered", call("missed", "customer", "no_answer").callTitle)
        assertEquals("Call cancelled", call("missed", "customer", "cancelled").callTitle)
        assertEquals("Call declined", call("missed", "agent", "declined").callTitle)
        assertTrue(call("missed", "agent", "no_answer").callAlert)
        assertFalse(call("missed", "agent", "declined").callAlert)
        assertFalse(call("missed", "customer", "no_answer").callAlert)
    }
}
