package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class SupportChatTest {
    private val reply = """{"conversation":{"id":"c1","status":"bot"},"messages":[{"id":"m1","author":"customer","body":"Hi","at":"2026-12-08T10:00:00Z"},{"id":"m2","author":"bot","body":"Hello!","at":"2026-12-08T10:00:01Z"},{"id":"x","author":"hacker","body":"no","at":"now"}]}"""

    @Test fun theCustomerChatsWithTheAIAgentAndAsksForAPerson() {
        val posts = mutableListOf<Pair<String, String>>()
        var handoff = 200
        val t = object : FakeTransport() {
            override fun get(url: String, headers: Map<String, String>) = 200 to reply
            override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
                if (url.endsWith("/v1/graphql")) return 404 to ""
                posts += url to body
                return 200 to reply
            }
            override fun post(url: String, headers: Map<String, String>, body: String): Int { posts += url to body; return if (url.endsWith("/handoff")) handoff else 200 }
        }
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage(), t, { 1_796_000_000_000L }, Executor { it.run() })
        val chat = e.supportChat()!!
        assertEquals(listOf("customer", "bot"), chat.messages.map { it.author })
        assertTrue(chat.messages[0].mine)
        val after = e.sendSupportMessage("  Hi ", current = SupportChat("c1", "bot", listOf(chat.messages[0])))!!
        assertEquals(listOf("m1", "m2"), after.messages.map { it.id })
        assertEquals("Hi", JSONObject(posts.last().second).getString("body"))
        assertNull(e.sendSupportMessage("   "))
        assertEquals(Handoff.CONNECTING, e.talkToPerson())
        handoff = 402
        assertEquals(Handoff.TEAM_UNAVAILABLE, e.talkToPerson())
    }

    @Test fun theLiveSocketSubscribesAfterTheAckAndReportsARingingCall() {
        val sent = mutableListOf<String>()
        val pushes = mutableListOf<SupportChat?>()
        assertEquals("Bearer pk_x", JSONObject(LiveChatSocket.init("pk_x", "inst_1")).getJSONObject("payload").getString("authorization"))
        LiveChatSocket.handle("""{"type":"connection_ack"}""", { sent += it }, { pushes += it })
        assertTrue(JSONObject(sent.single()).getJSONObject("payload").getString("query").contains("myChat"))
        LiveChatSocket.handle("""{"id":"1","type":"next","payload":{"data":{"myChat":{"id":"c1","status":"assigned","messages":[],"call":{"id":"k1","status":"ringing","startedBy":"agent"}}}}}""", { sent += it }, { pushes += it })
        assertEquals("k1", pushes.single()?.call?.id)
        assertTrue(pushes.single()!!.withPerson)
    }
}
