package io.ftengage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class InboxTest {
    private val feed = """{"unread":1,"messages":[{"id":"m1","title":"Your card","body":"Order it","imageUrl":"https://cdn.example.com/c.png","deepLink":"kudi://cards","createdAt":"2026-12-02T10:00:00Z","read":false},{"id":"m2","title":"Old","read":true,"imageUrl":null},{"title":"no id"}]}"""

    @Test fun theInboxIsReadAndActionsTellTheServer() {
        val reads = mutableListOf<String>()
        val t = object : FakeTransport() {
            override fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
                reads += url
                return 200 to feed
            }
        }
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage(), t, { 1_796_000_000_000L }, Executor { it.run() })
        val inbox = e.inbox()!!
        assertEquals(listOf("m1", "m2"), inbox.messages.map { it.id })
        assertEquals(1, inbox.unread)
        assertEquals("kudi://cards", inbox.messages[0].deepLink)
        assertNull(inbox.messages[1].imageUrl)
        assertTrue(reads.last().contains("/v1/inbox?installId="))
        assertTrue(e.markInboxRead(listOf("m1")))
        assertTrue(e.removeFromInbox(listOf("m2")))
        assertFalse(e.markInboxRead(emptyList()))
        val posts = t.sent.filter { it.first.startsWith("/v1/inbox/") }
        assertEquals(listOf("/v1/inbox/read", "/v1/inbox/delete"), posts.map { it.first })
        assertEquals("m1", posts[0].third.getJSONArray("ids").getString(0))
        assertNull(Inbox.parse("not json"))
    }

    @Test fun aCardKeepsItsButtonsCategoryPinAndExpiry() {
        val card = Inbox.parse("""{"messages":[{"id":"m1","title":"Offer","category":"Offers","pinned":true,"expiresAt":"2026-12-04T10:00:00Z","buttons":[{"label":"Pay","link":"/pay"},{"link":"/nameless"},{"label":"Later"}]},{"id":"m2","title":"Old"}]}""")!!.messages
        assertEquals(listOf(InboxButton("Pay", "/pay"), InboxButton("Later", null)), card[0].buttons)
        assertEquals("Offers", card[0].category)
        assertTrue(card[0].pinned)
        assertEquals("2026-12-04T10:00:00Z", card[0].expiresAt)
        assertTrue(card[1].buttons.isEmpty())
        assertNull(card[1].category)
        assertFalse(card[1].pinned)
    }

    @Test fun aTappedPushGivesBackItsDeepLink() {
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage(), FakeTransport(), { 1_796_000_000_000L }, Executor { it.run() })
        assertEquals("kudi://cards", e.pushOpened(mapOf("stepId" to "s1", "deepLink" to "kudi://cards")))
        assertNull(e.pushOpened(mapOf("stepId" to "s2")))
        assertNull(pushLink(mapOf("deepLink" to "x".repeat(501))))
    }
}
