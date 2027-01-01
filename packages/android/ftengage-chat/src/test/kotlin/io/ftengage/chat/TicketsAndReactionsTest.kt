package io.ftengage.chat

import io.ftengage.MemoryStorage
import io.ftengage.chat.messenger.MessengerData
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private class TicketServer : ChatHttp {
    val asked = mutableListOf<String>()
    var refuse = false

    private fun whole() = JSONObject().put("state", "active").put("features", JSONObject().put("chats", true).put("tickets", true).put("reactions", true))
    private fun line(reactions: JSONArray = JSONArray()) = JSONObject().put("id", "m1").put("seq", 1).put("kind", "text").put("author", "agent").put("body", "Done.").put("reactions", reactions)
    private fun conversation() = JSONObject().put("id", "c1").put("state", "agent")
    private fun ticket() = JSONObject().put("id", "t1").put("number", 12).put("subject", "Transfer not received").put("status", "resolved").put("conversationId", "c1")

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> {
        val path = url.substringAfter("https://api.test").substringBefore("?")
        asked += "$method $path"
        if (path.endsWith("/reaction") && refuse) return 403 to JSONObject().put("error", "reactions_off").toString()
        val out = when (path) {
            "/v1/chat/session" -> whole().put("token", "t").put("expiresAt", "2099-01-01T00:00:00.000Z").put("conversations", JSONArray().put(conversation()))
            "/v1/chat/state" -> whole()
            "/v1/chat/messages" -> JSONObject().put("conversation", conversation()).put("messages", JSONArray().put(line()))
            "/v1/chat/tickets" -> JSONObject().put("tickets", JSONArray().put(ticket()))
            "/v1/chat/tickets/t1" -> ticket().put("timeline", JSONArray().put(JSONObject().put("at", "2027-01-01T09:00:00.000Z").put("status", "open")))
            "/v1/chat/messages/m1/reaction" -> JSONObject().put("message", line(if (method == "PUT") JSONArray().put(JSONObject().put("emoji", "👍").put("by", "customer")) else JSONArray()))
            else -> JSONObject()
        }
        return 200 to out.toString()
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray) = 200
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class TicketsAndReactionsTest {
    private fun start(server: TicketServer) = runBlocking {
        FtEngageChat.start("ck_test_x", "https://api.test", storage = MemoryStorage(), http = server, scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined))
    }

    @Test fun ticketsAreUnknownUntilAskedForAndCarryATimeline() = runBlocking {
        val chat = start(TicketServer())
        val data = MessengerData(chat, jitter = { 0 })
        data.start()
        assertNull(data.snapshot.value.tickets)
        data.loadTickets()
        assertEquals(12, data.snapshot.value.tickets?.first()?.number)
        assertEquals(1, data.ticket("t1")?.timeline?.size)
    }

    @Test fun aReactionIsPutRemovedAndPutBackWhenRefused() = runBlocking {
        val server = TicketServer()
        val chat = start(server)
        chat.refresh()
        assertTrue(chat.react("m1", "👍"))
        assertEquals("👍", chat.snapshot.value.messages.first().myReaction)
        assertTrue(chat.react("m1", null))
        assertNull(chat.snapshot.value.messages.first().myReaction)
        assertTrue("DELETE /v1/chat/messages/m1/reaction" in server.asked)
        server.refuse = true
        assertFalse(chat.react("m1", "👍"))
        assertNull(chat.snapshot.value.messages.first().myReaction)
    }
}
