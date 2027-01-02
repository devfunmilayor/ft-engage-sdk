package io.ftengage.chat

import io.ftengage.MemoryStorage
import io.ftengage.chat.messenger.MessengerData
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private class RefusingServer : ChatHttp {
    var refused = false
    var down = false

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> {
        if (down) throw java.io.IOException("offline")
        val path = url.substringAfter("https://api.test").substringBefore("?")
        val conversation = """{"id":"c1","state":"open","createdAt":"2027-01-01T10:00:00.000Z","lastSeq":0}"""
        if (refused && path == "/v1/chat/history") return 403 to """{"error":"identity_required"}"""
        return 200 to when (path) {
            "/v1/chat/session" -> """{"token":"t","expiresAt":"2099-01-01T00:00:00.000Z","state":"active","theme":{},"options":{},"conversations":[$conversation]}"""
            "/v1/chat/messages" -> """{"conversation":$conversation,"messages":[],"more":false}"""
            "/v1/chat/state" -> """{"state":"active","features":{"chats":true,"history":true}}"""
            "/v1/chat/history" -> """{"chats":[]}"""
            else -> "{}"
        }
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray) = 200
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MessengerRefusalTest {
    private suspend fun start(server: RefusingServer, store: MemoryStorage, user: String?) =
        FtEngageChat.start("ck_test_x", "https://api.test", storage = store, installId = "inst_1", userId = user, http = server, scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined))

    @Test fun aRefusedListStaysRefusedUntilItCanBeRead() = runBlocking {
        val server = RefusingServer().apply { refused = true }
        val data = MessengerData(start(server, MemoryStorage(), "ada"), jitter = { 0 })
        data.start()
        data.loadHistory()
        data.loadState()
        assertEquals("signin", data.snapshot.value.status)

        server.refused = false
        data.reload()
        assertEquals("ready", data.snapshot.value.status)
    }

    private fun leftBehind(next: String?) = runBlocking {
        val server = RefusingServer()
        val store = MemoryStorage()
        val first = start(server, store, "ada")
        server.down = true
        first.send("only mine")
        val chat = start(server, store, next)
        assertNull(chat.snapshot.value.conversation)
        assertTrue(chat.snapshot.value.messages.isEmpty())
    }

    @Test fun keptChatsAreNotShownToAnotherPerson() = leftBehind("bayo")

    @Test fun keptChatsAreNotShownAfterSigningOut() = leftBehind(null)
}
