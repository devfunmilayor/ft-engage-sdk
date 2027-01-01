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
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private class ExtrasServer : ChatHttp {
    val bodies = mutableListOf<String>()

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> {
        body?.let { bodies += it }
        val path = url.substringAfter("https://api.test").substringBefore("?")
        if (path.endsWith("/mute")) return 403 to JSONObject().put("error", "mute_off").toString()
        if (path.endsWith("/email")) return 409 to JSONObject().put("error", "no_email").toString()
        val article = JSONObject().put("id", "a1").put("title", "Refunds").put("topic", "Money").put("summary", "Days")
        val topics = JSONArray().put(JSONObject().put("id", "t1").put("title", "Cards")).put(JSONObject().put("title", "no id"))
        val whole = JSONObject().put("state", "active").put("features", JSONObject().put("chats", true).put("mute", true).put("topics", topics))
        val out = when (path) {
            "/v1/chat/session" -> whole.put("token", "t").put("expiresAt", "2099-01-01T00:00:00.000Z").put("conversations", JSONArray())
            "/v1/chat/state" -> whole
            "/v1/chat/help" -> JSONObject().put("mostRead", JSONArray().put(article))
            "/v1/chat/help/a1" -> article.put("body", JSONArray().put("Five days."))
            else -> JSONObject()
        }
        return 200 to out.toString()
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray) = 200
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MessengerRoundTwoTest {
    @Test fun servedHelpMuteEmailAndTopics() = runBlocking {
        val server = ExtrasServer()
        val chat = FtEngageChat.start("ck_test_x", "https://api.test", storage = MemoryStorage(), http = server, scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined))
        val data = MessengerData(chat, jitter = { 0 })
        data.start()
        assertEquals(listOf("Cards"), data.snapshot.value.features.topics.map { it.title })
        assertEquals(listOf("Refunds"), data.servedHelp.search("").map { it.title })
        assertEquals(listOf("Five days."), data.servedHelp.article("a1")?.body)
        assertFalse(data.setChatMuted("c1", true))
        assertTrue(data.snapshot.value.features.mutedChats.isEmpty())
        assertEquals("There is no email address on your account.", data.emailChat("c1"))
        chat.openNewConversation()
        chat.send("Cards", topicId = "t1")
        assertTrue(server.bodies.any { JSONObject(it).optString("topicId") == "t1" })
    }
}
