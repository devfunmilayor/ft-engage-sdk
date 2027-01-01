package io.ftengage.chat

import io.ftengage.MemoryStorage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

open class FakeChatServer : ChatHttp {
    var online = true
    var paused = false
    var conversation: JSONObject? = null
    val messages = mutableListOf<JSONObject>()
    var puts = 0
    val screenCalls = mutableListOf<String>()
    var colors: JSONObject? = null
    val sessionBodies = mutableListOf<JSONObject>()
    var conduct: JSONObject? = null

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> {
        if (!online) throw java.io.IOException("offline")
        if (paused) return 402 to JSONObject().put("error", "chat_paused").put("state", "paused").toString()
        val b = body?.let { JSONObject(it) } ?: JSONObject()
        val path = url.substringAfter("https://api.test").substringBefore("?")
        return when ("$method $path") {
            "POST /v1/chat/session" -> 200 to JSONObject().put("token", "cs1.t").put("expiresAt", "2099-01-01T00:00:00.000Z").put("state", "trial")
                .also { sessionBodies += b }
                .put("theme", JSONObject().put("teamName", "Acme Support").apply { colors?.let { put("colors", it).put("palette", "berry") } }).put("options", JSONObject()).put("conversations", JSONArray(listOfNotNull(conversation))).toString()
            "POST /v1/chat/messages" -> {
                if (b.optString("body") == "x".repeat(10)) return 400 to JSONObject().put("error", "too_long").toString()
                messages.firstOrNull { it.optString("clientId") == b.optString("clientId") }?.let { dup ->
                    return 200 to JSONObject().put("conversation", conversation).put("messages", JSONArray().put(dup)).toString()
                }
                val c = conversation ?: JSONObject().put("id", "c1").put("state", "bot").put("lastSeq", 0).also { conversation = it }
                val seq = c.optInt("lastSeq") + 1
                c.put("lastSeq", seq)
                val m = JSONObject().put("id", "m$seq").put("seq", seq).put("kind", b.optString("kind")).put("author", "customer").put("body", b.optString("body"))
                    .put("clientId", b.optString("clientId")).put("at", nowIso())
                b.optStringOrNull("replyTo")?.let { m.put("replyTo", it) }
                b.optJSONObject("attachment")?.let { m.put("attachment", it) }
                messages += m
                200 to JSONObject().put("conversation", c).put("messages", JSONArray().put(m)).apply { conduct?.let { put("conduct", it) } }.toString()
            }
            "GET /v1/chat/messages" -> 200 to JSONObject().put("conversation", conversation).put("messages", JSONArray(messages)).toString()
            "POST /v1/chat/uploads" -> 200 to JSONObject().put("conversationId", "c1").put("key", "chat/c1/abc").put("url", "https://storage.test/put").toString()
            "POST /v1/chat/end" -> {
                conversation?.put("state", "ended")?.put("endedBy", "customer")
                200 to JSONObject().put("conversation", conversation).toString()
            }
            "POST /v1/chat/rating" -> {
                conversation?.put("rating", b.optInt("rating"))
                200 to JSONObject().put("conversation", conversation).toString()
            }
            "POST /v1/chat/screen", "POST /v1/chat/screen/frame" -> {
                screenCalls += "$path ${b.optStringOrNull("action") ?: b.optString("frame")}"
                200 to JSONObject().put("ok", true).toString()
            }
            else -> 200 to JSONObject().put("ok", true).toString()
        }
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray): Int {
        puts += 1
        return 200
    }
}

class ChatEngineTest {
    private suspend fun TestScope.start(server: FakeChatServer, store: MemoryStorage = MemoryStorage()) =
        FtEngageChat.start("ck_test_x", "https://api.test", storage = store, http = server, scope = CoroutineScope(SupervisorJob() + StandardTestDispatcher(testScheduler)))

    @Test fun sendsTextAndPicturesAndShowsTheTheme() = runTest {
        val server = FakeChatServer()
        val chat = start(server)
        assertEquals("ready", chat.snapshot.value.status)
        assertEquals("Acme Support", chat.snapshot.value.theme.teamName)
        chat.send("  My transfer failed  ")
        runCurrent()
        assertEquals(listOf("My transfer failed"), chat.snapshot.value.messages.map { it.body })
        assertEquals("c1", chat.snapshot.value.conversation?.id)
        chat.sendMedia("image", byteArrayOf(1, 2, 3), "image/jpeg", ChatAttachment(mime = "image/jpeg", w = 4, h = 3), replyTo = "m1")
        runCurrent()
        assertEquals(1, server.puts)
        assertEquals("chat/c1/abc", chat.snapshot.value.messages.last().attachment?.key)
        assertEquals("m1", chat.snapshot.value.messages.last().replyTo)
        chat.dispose()
    }

    @Test fun anUploadSaysHowFarItHasGot() = runTest {
        val seen = mutableListOf<Int>()
        lateinit var chat: FtEngageChat
        val server = object : FakeChatServer() {
            override suspend fun putReporting(url: String, headers: Map<String, String>, body: ByteArray, onSent: (Int) -> Unit): Int {
                for (sent in listOf(2, 4)) {
                    onSent(sent)
                    kotlinx.coroutines.yield()
                    chat.snapshot.value.upload?.let { seen += it.percent }
                }
                return 200
            }
        }
        chat = start(server)
        chat.sendMedia("image", byteArrayOf(1, 2, 3, 4), "image/jpeg", ChatAttachment(mime = "image/jpeg"))
        runCurrent()
        assertEquals(listOf(50, 100), seen)
        assertNull(chat.snapshot.value.upload)
        chat.dispose()
    }

    @Test fun foulLanguageBringsAConductNoticeThatIsClearedOnceSeen() = runTest {
        val server = FakeChatServer().apply { conduct = JSONObject().put("level", "warning").put("strikes", 1).put("text", "Warning 1 of 2.") }
        val chat = start(server)
        assertNull(chat.snapshot.value.conduct)
        chat.send("this is rubbish")
        runCurrent()
        assertEquals(ChatConduct("warning", 1, "Warning 1 of 2."), chat.snapshot.value.conduct)
        assertTrue(!chat.snapshot.value.conduct!!.strict)
        chat.dismissConduct()
        assertNull(chat.snapshot.value.conduct)
        chat.dispose()
    }

    @Test fun offlineMessagesSurviveARestartAndSendOnce() = runTest {
        val server = FakeChatServer().apply { online = false }
        val store = MemoryStorage()
        val first = start(server, store)
        assertEquals("offline", first.snapshot.value.status)
        first.send("Hello from the bus")
        runCurrent()
        assertTrue(first.snapshot.value.messages.single().pending)
        assertTrue(first.snapshot.value.messages.single().failed)
        first.dispose()

        server.online = true
        val second = start(server, store)
        runCurrent()
        assertEquals(1, server.messages.size)
        assertEquals(listOf("Hello from the bus"), second.snapshot.value.messages.map { it.body })
        assertTrue(second.snapshot.value.messages.none { it.pending })
        second.dispose()
    }

    @Test fun endingLocksTheChatAndTheRatingIsSaved() = runTest {
        val server = FakeChatServer()
        val chat = start(server)
        chat.send("Hi")
        runCurrent()
        chat.end()
        assertEquals(true, chat.snapshot.value.conversation?.ended)
        chat.send("Still there?")
        assertEquals(1, chat.snapshot.value.messages.size)
        chat.rate(5, "Quick help")
        assertEquals(5, chat.snapshot.value.conversation?.rating)
        chat.startNewChat()
        assertNull(chat.snapshot.value.conversation)
        assertEquals("c1", chat.snapshot.value.earlier.first().id)
        chat.dispose()
    }

    @Test fun aPausedTrialShowsPaused() = runTest {
        val chat = start(FakeChatServer().apply { paused = true })
        assertEquals("paused", chat.snapshot.value.status)
        chat.dispose()
    }

    private fun mode(header: String) = JSONObject().put("background", "#F5F6F8").put("header", header).put("onHeader", "#FFFFFF").put("accent", header)
        .put("onAccent", "#FFFFFF").put("mine", "#F8E4EC").put("onMine", "#0A0B0E").put("theirs", "#FFFFFF").put("onTheirs", "#0A0B0E")
        .put("muted", "#5A606B").put("tick", "#A1265A").put("link", "#A1265A")

    @Test fun theServerPaletteIsReadAndTheNotificationSwitchIsSentAndRemembered() = runTest {
        val server = FakeChatServer().apply { colors = JSONObject().put("light", mode("#C02E6B")).put("dark", mode("#5A1532")) }
        val store = MemoryStorage()
        val chat = start(server, store)
        assertEquals("berry", chat.snapshot.value.theme.palette)
        assertEquals("#C02E6B", chat.snapshot.value.theme.light?.header)
        assertEquals("#5A1532", chat.snapshot.value.theme.dark?.header)
        assertEquals(true, server.sessionBodies.last().getBoolean("notify"))
        chat.setNotifications(false)
        runCurrent()
        assertEquals(false, chat.snapshot.value.notify)
        assertEquals(false, server.sessionBodies.last().getBoolean("notify"))
        chat.dispose()
        val again = start(server, store)
        assertEquals(false, again.snapshot.value.notify)
        again.dispose()
        assertNull(ChatTheme.from(JSONObject().put("colors", JSONObject().put("light", JSONObject().put("header", "red")).put("dark", mode("#111111")))).light)
    }

    @Test fun theAITypesAsAIAssistantAndRepPhotosArrive() = runTest {
        val chat = start(FakeChatServer())
        chat.send("Hi")
        runCurrent()
        chat.onEvent(JSONObject().put("type", "typing").put("on", true).put("name", JSONObject.NULL))
        assertEquals("AI assistant", chat.snapshot.value.agentTyping)
        chat.onEvent(JSONObject().put("type", "message").put("message", JSONObject().put("id", "m2").put("seq", 2).put("kind", "text").put("author", "bot").put("body", "Hello").put("at", nowIso())))
        assertNull(chat.snapshot.value.agentTyping)
        chat.onEvent(JSONObject().put("type", "conversation").put("conversation", JSONObject().put("id", "c1").put("state", "agent").put("agentName", "Ada").put("agentAvatarUrl", "https://api.test/a").put("lastSeq", 2)))
        assertEquals("https://api.test/a", chat.snapshot.value.conversation?.agentAvatarUrl)
        chat.onEvent(JSONObject().put("type", "message").put("message", JSONObject().put("id", "m3").put("seq", 3).put("kind", "system").put("author", "system").put("body", "Ada joined").put("meta", JSONObject().put("event", "joined").put("name", "Ada").put("avatarUrl", "https://api.test/b")).put("at", nowIso())))
        assertEquals("https://api.test/b", chat.snapshot.value.messages.last().meta?.avatarUrl)
        assertEquals("0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b", io.ftengage.chatPushConversation(mapOf("ftengage_type" to "chat", "conversationId" to "0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b")))
        assertNull(io.ftengage.chatPushConversation(mapOf("conversationId" to "0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b")))
        chat.dispose()
    }

    @Test fun liveEventsUpdateTypingTicksAndMessages() = runTest {
        val chat = start(FakeChatServer())
        chat.send("Hi")
        runCurrent()
        chat.onEvent(JSONObject().put("type", "typing").put("on", true).put("name", "Ada"))
        assertEquals("Ada", chat.snapshot.value.agentTyping)
        chat.onEvent(JSONObject().put("type", "message").put("message", JSONObject().put("id", "m2").put("seq", 2).put("kind", "text").put("author", "agent").put("body", "On it").put("at", nowIso())))
        assertNull(chat.snapshot.value.agentTyping)
        assertEquals("On it", chat.snapshot.value.messages.last().body)
        assertEquals(2, chat.snapshot.value.conversation?.lastSeq)
        chat.onEvent(JSONObject().put("type", "cursor").put("customerDeliveredSeq", 2).put("customerReadSeq", 2).put("agentReadSeq", 1))
        assertEquals(1, chat.snapshot.value.conversation?.agentReadSeq)
        chat.dispose()
    }

    @Test fun aReplyToAPendingMessagePointsAtItsStoredCopyAndARefusedMessageLeavesTheQueue() = runTest {
        val server = FakeChatServer()
        val chat = start(server)
        chat.send("first")
        val pendingId = chat.snapshot.value.messages.first().id
        chat.send("quoting the first", replyTo = pendingId)
        chat.send("x".repeat(10))
        chat.send("after the refused one")
        runCurrent()
        assertEquals("m1", server.messages[1].optString("replyTo"))
        assertEquals(listOf("first", "quoting the first", "after the refused one"), chat.snapshot.value.messages.map { it.body })
        assertEquals("too_long", chat.snapshot.value.error)
        assertTrue(chat.snapshot.value.messages.none { it.pending })
        chat.dispose()
    }

    @Test fun screenSharingAskAgreeFramePointStop() = runTest {
        val server = FakeChatServer()
        val chat = start(server)
        chat.send("The pay button does nothing")
        runCurrent()
        assertEquals(false, chat.sendScreenFrame("data:image/jpeg;base64,AA=="))
        chat.onEvent(JSONObject().put("type", "screen").put("action", "ask").put("data", "Ada"))
        assertEquals("asked", chat.snapshot.value.screen)
        assertEquals("Ada", chat.snapshot.value.screenAskedBy)
        chat.answerScreenShare(true)
        assertEquals("on", chat.snapshot.value.screen)
        assertEquals(true, chat.sendScreenFrame("data:image/jpeg;base64,AA=="))
        chat.onEvent(JSONObject().put("type", "screen").put("action", "point").put("data", "0.5000,0.2500"))
        assertEquals(0.5, chat.snapshot.value.point!!.x, 0.0)
        assertEquals(0.25, chat.snapshot.value.point!!.y, 0.0)
        chat.stopScreenShare()
        assertNull(chat.snapshot.value.screen)
        assertEquals(listOf("/v1/chat/screen accept", "/v1/chat/screen/frame data:image/jpeg;base64,AA==", "/v1/chat/screen stop"), server.screenCalls)
        chat.dispose()
    }
}
