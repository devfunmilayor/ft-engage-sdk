package io.ftengage.chat

import io.ftengage.MemoryStorage
import io.ftengage.chat.messenger.MessengerData
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Two open chats, answers that can be held back, and a record of where each message went. */
private class SlowServer : ChatHttp {
    val sentTo = mutableListOf<String?>()
    private val held = HashMap<String, CompletableDeferred<Unit>>()
    var down = false

    fun hold(key: String) = CompletableDeferred<Unit>().also { held[key] = it }

    private fun conversation(id: String) = """{"id":"$id","state":"agent","createdAt":"2027-01-01T10:00:00.000Z","lastSeq":1,"customerReadSeq":1}"""

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> {
        if (down) throw java.io.IOException("offline")
        val path = url.substringAfter("https://api.test").substringBefore("?")
        val query = url.substringAfter("?", "").split("&").associate { it.substringBefore("=") to it.substringAfter("=", "") }
        val asked = query["conversationId"].orEmpty()
        val q = query["q"].orEmpty()
        held.remove("$method $path $asked$q".trim())?.await()
        return 200 to when {
            path == "/v1/chat/session" -> """{"token":"t","expiresAt":"2099-01-01T00:00:00.000Z","state":"active","theme":{},"options":{},"conversations":[${conversation("a")},${conversation("b")}]}"""
            path == "/v1/chat/history" -> """{"chats":[{"id":"found_$q","state":"agent"}]}"""
            path == "/v1/chat/messages" && method == "GET" -> {
                val id = asked.ifEmpty { "a" }
                """{"conversation":${conversation(id)},"messages":[{"id":"m_$id","seq":1,"kind":"text","author":"agent","body":"hello from $id","at":"2027-01-01T10:00:00.000Z"}],"more":false}"""
            }
            path == "/v1/chat/messages" -> {
                val to = JSONObject(body!!).optString("conversationId").ifEmpty { null }
                sentTo += to
                """{"conversation":${conversation(to ?: "n")},"messages":[]}"""
            }
            else -> "{}"
        }
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray) = 200
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ChatSlowNetworkTest {
    private suspend fun onA(server: SlowServer) =
        FtEngageChat.start("ck_test_x", "https://api.test", storage = MemoryStorage(), http = server, scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)).also { it.view("a") }

    private val FtEngageChat.bodies get() = snapshot.value.messages.map { it.body }

    @Test fun aMessageGoesToTheChatItWasWrittenIn() = runBlocking {
        val server = SlowServer()
        val chat = onA(server)
        server.down = true
        chat.send("for a")
        server.down = false
        chat.view("b")
        chat.refresh()
        assertEquals(listOf("a"), server.sentTo)
        assertEquals("b", chat.snapshot.value.conversation?.id)
        assertEquals(listOf("hello from b"), chat.bodies)
    }

    @Test fun aLateReplyDoesNotBringBackTheChatThatWasLeft() = runBlocking {
        val server = SlowServer()
        val chat = onA(server)
        val late = server.hold("GET /v1/chat/messages a")
        val refreshing = async(start = CoroutineStart.UNDISPATCHED) { chat.refresh() }
        chat.view("b")
        late.complete(Unit)
        refreshing.await()
        assertEquals("b", chat.snapshot.value.conversation?.id)
        assertEquals(listOf("hello from b"), chat.bodies)
    }

    @Test fun aNewChatIsNotReplacedByALateReply() = runBlocking {
        val server = SlowServer()
        val chat = onA(server)
        val late = server.hold("GET /v1/chat/messages a")
        val refreshing = async(start = CoroutineStart.UNDISPATCHED) { chat.refresh() }
        chat.openNewConversation()
        late.complete(Unit)
        refreshing.await()
        assertNull(chat.snapshot.value.conversation)
    }

    @Test fun aSlowSearchDoesNotReplaceTheOneTypedAfterIt() = runBlocking {
        val server = SlowServer()
        val data = MessengerData(onA(server), jitter = { 0 })
        val late = server.hold("GET /v1/chat/history re")
        val first = async(start = CoroutineStart.UNDISPATCHED) { data.loadHistory("re") }
        data.loadHistory("refund")
        late.complete(Unit)
        first.await()
        assertEquals("refund", data.snapshot.value.query)
        assertEquals("found_refund", data.snapshot.value.history!!.single().id)
    }
}
