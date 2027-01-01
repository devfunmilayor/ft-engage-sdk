package io.ftengage.chat

import android.graphics.Bitmap
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import io.ftengage.MemoryStorage
import io.ftengage.chat.messenger.CallAudioFactory
import io.ftengage.chat.messenger.CallFilter
import io.ftengage.chat.messenger.CallPhase
import io.ftengage.chat.messenger.MessengerCall
import io.ftengage.chat.messenger.MessengerData
import io.ftengage.chat.messenger.MessengerFeatures
import io.ftengage.chat.messenger.MessengerTab
import io.ftengage.chat.messenger.visibleTabs
import io.ftengage.chat.messenger.ui.EngageMessengerScreen
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import android.view.View
import androidx.compose.ui.platform.LocalView
import io.ftengage.engageConversation
import io.ftengage.readScreen
import io.ftengage.chat.messenger.ui.EngageMessenger
import io.ftengage.chat.messenger.ui.EngageMessengerActivity
import org.junit.Assert.assertNull
import org.robolectric.Robolectric
import org.robolectric.RuntimeEnvironment
import java.io.File

private class MessengerServer : ChatHttp {
    val asked = mutableListOf<String>()
    val bodies = mutableListOf<JSONObject>()
    var tourDone = false
    var state = "active"
    var inbox = true

    private fun features() = JSONObject("""{"chats":true,"calls":true,"customerCalls":true,"history":true,"help":false,"attachments":true,"voiceNotes":true,"screenShare":true,"tabs":{"order":["chats","calls","updates","help"],"first":"chats"}}""")
        .put("inbox", inbox).put("walkthrough", JSONObject().put("on", true).put("version", 2).put("done", tourDone).put("text", JSONObject().put("welcome", "Hello from Acme")))

    private fun whole() = JSONObject().put("state", state).put("features", features()).put("badges", JSONObject().put("chats", 2).put("missedCalls", 1).put("inbox", 1))
        .put("theme", JSONObject().put("teamName", "Acme").put("accent", "#0E7C66")).put("team", JSONObject().put("online", true))

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> {
        val path = url.substringAfter("https://api.test")
        asked += "$method $path"
        body?.let { bodies += JSONObject(it) }
        val out = when (path.substringBefore("?")) {
            "/v1/chat/session" -> whole().put("token", "t").put("expiresAt", "2099-01-01T00:00:00.000Z").put("options", JSONObject()).put("conversations", JSONArray())
            "/v1/chat/state" -> whole()
            "/v1/chat/history" -> JSONObject().put("chats", JSONArray()
                .put(JSONObject().put("id", "c1").put("title", "Transfer not received").put("state", "agent").put("agentName", "Tobi").put("agentOnline", true).put("unread", 2)
                    .put("lastMessage", JSONObject().put("preview", "I can see the reversal").put("author", "agent").put("kind", "text")).put("lastMessageAt", nowIso()))
                .put(JSONObject().put("id", "c0").put("title", "Dollar card rate").put("state", "ended").put("unread", 0).put("lastMessageAt", "2026-12-01T10:00:00.000Z")))
            "/v1/chat/calls" -> JSONObject().put("calls", if (path.contains("filter=missed")) JSONArray() else JSONArray()
                .put(JSONObject().put("id", "k1").put("conversationId", "c1").put("direction", "missed").put("startedAt", nowIso()).put("agentName", "Tobi"))
                .put(JSONObject().put("id", "k2").put("conversationId", "c1").put("direction", "dialled").put("startedAt", nowIso()).put("seconds", 252)))
            "/v1/chat/inbox" -> JSONObject().put("messages", JSONArray().put(JSONObject().put("id", "u1").put("title", "New card design").put("body", "It is on its way.").put("read", false)))
            else -> JSONObject()
        }
        if (method == "POST" && path == "/v1/chat/calls") return 409 to JSONObject().put("error", "minutes_used").toString()
        return 200 to out.toString()
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray) = 200
}

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w393dp-h852dp-xxhdpi")
class MessengerTest {
    @get:Rule val compose = createComposeRule()

    private fun start(server: MessengerServer) = runBlocking {
        FtEngageChat.start("ck_test_x", "https://api.test", storage = MemoryStorage(), http = server, scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined))
    }

    @Test fun readsOnlyWhatChangedAndKeepsTheTourOnTheDevice() = runBlocking {
        val server = MessengerServer()
        val data = MessengerData(start(server), jitter = { 0 })
        data.start()
        assertTrue(server.bodies.any { it.optJSONObject("client")?.optInt("messenger") == 1 })
        assertEquals("ready", data.snapshot.value.status)
        assertEquals(2, data.snapshot.value.badges.chats)
        assertEquals(listOf(MessengerTab.CHATS, MessengerTab.CALLS, MessengerTab.UPDATES), visibleTabs(data.snapshot.value.features, help = true))
        data.loadCalls()
        data.seeCalls()
        assertEquals(0, data.snapshot.value.badges.missedCalls)
        data.loadCalls(CallFilter.MISSED)
        assertTrue(data.snapshot.value.calls!!.isEmpty())
        data.loadInbox()
        data.readInbox(listOf("u1"))
        assertEquals(0, data.snapshot.value.badges.inbox)

        assertTrue(data.tourDue())
        data.saveTour("skipped", 1)
        assertFalse(data.tourDue())
        assertTrue("PUT /v1/chat/tour" in server.asked)

        server.asked.clear()
        data.overview(listOf("inbox"))
        assertEquals(listOf("GET /v1/chat/state", "GET /v1/chat/inbox"), server.asked)
        data.dispose()
    }

    @Test fun switchedOffPartsAreAbsentAndAPausedPlanStopsChatOnly() = runBlocking {
        assertEquals(listOf(MessengerTab.CHATS), visibleTabs(MessengerFeatures(chats = false), help = false))
        val server = MessengerServer().apply { state = "paused" }
        val data = MessengerData(start(server), jitter = { 0 })
        data.start()
        assertEquals("paused", data.snapshot.value.status)
        data.loadInbox()
        assertEquals(1, data.snapshot.value.inbox?.size)
        data.loadHistory()
        assertFalse(server.asked.any { it.startsWith("GET /v1/chat/history") })
    }

    @Test fun aRefusedCallSaysWhyAndADeclinedOneTellsTheServer() = runBlocking {
        val server = MessengerServer()
        val chat = FtEngageChat.start("ck_test_x", "https://api.test", "ws://127.0.0.1:1/graphql", storage = MemoryStorage(), http = server, scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined))
        val data = MessengerData(chat, jitter = { 0 })
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val none = CallAudioFactory { _, _ -> error("no audio before the server agrees") }
        val refused = MessengerCall(data, "Tobi", null, context, none)
        refused.start("c1")
        assertEquals(CallPhase.REFUSED, refused.snapshot.value.phase)
        assertEquals("minutes_used", refused.snapshot.value.refusal)
        val ringing = MessengerCall(data, "Tobi", "k9", context, none)
        ringing.end(action = "decline")
        assertTrue("POST /v1/chat/calls/k9/decline" in server.asked)
        assertEquals(CallPhase.ENDED, ringing.snapshot.value.phase)
        data.dispose()
        chat.dispose()
    }

    @Test fun aPinnedChatStaysPinnedOnThisDevice() = runBlocking {
        val chat = start(MessengerServer())
        val data = MessengerData(chat, jitter = { 0 })
        data.start()
        data.togglePin("c0")
        val again = MessengerData(chat, jitter = { 0 })
        again.start()
        assertEquals(setOf("c0"), again.snapshot.value.pins)
        again.togglePin("c0")
        assertTrue(again.snapshot.value.pins.isEmpty())
        data.dispose()
        again.dispose()
    }

    @Test fun searchKeepsTheMessagesThatHoldTheWords() {
        fun msg(body: String, deleted: Boolean = false, author: String = "agent") =
            ChatMessage.from(JSONObject().put("id", body).put("seq", 1).put("author", author).put("kind", if (author == "system") "system" else "text").put("body", body).put("deleted", deleted).put("at", "2026-12-30T10:00:00.000Z"))
        val all = listOf(msg("Your Transfer is on its way"), msg("transfer failed", deleted = true), msg("transfer", author = "system"), msg("Thanks"))
        assertEquals(listOf("Your Transfer is on its way"), searchMessages(all, " transfer ").map { it.id })
        assertEquals(all, searchMessages(all, " "))
        assertEquals(listOf(2..4, 8..10), matchRanges("a (b) A (B)", "(b)"))
    }

    private fun settle(ms: Long = 1500) {
        repeat((ms / 100).toInt()) {
            compose.mainClock.advanceTimeBy(100)
            org.robolectric.shadows.ShadowLooper.idleMainLooper()
        }
    }

    private fun shot(name: String) {
        settle(300)
        val dir = System.getenv("SHOTS") ?: return
        val wmg = Class.forName("android.view.WindowManagerGlobal").getMethod("getInstance").invoke(null)
        @Suppress("UNCHECKED_CAST")
        val views = wmg.javaClass.getDeclaredField("mViews").apply { isAccessible = true }.get(wmg) as List<android.view.View>
        val bitmap = Bitmap.createBitmap(views.first().width, views.first().height, Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(bitmap)
        views.forEach { it.draw(canvas) }
        File(dir, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test fun theMessengerWalksThroughThenShowsItsTabs() {
        val server = MessengerServer()
        val chat = start(server)
        compose.mainClock.autoAdvance = false
        compose.setContent { EngageMessengerScreen(chat, onClose = {}, dark = false, data = MessengerData(chat, jitter = { 0 })) }
        settle()
        compose.onNodeWithText("Hello from Acme").assertExists()
        shot("messenger_tour_welcome")
        compose.onNodeWithText("Next").performClick()
        settle()
        shot("messenger_tour_step")
        compose.onNodeWithText("Skip").performClick()
        settle()
        compose.onNodeWithText("Transfer not received").assertExists()
        compose.onNodeWithText("Ended").assertExists()
        shot("messenger_chats")
        compose.onNodeWithText("Calls").performClick()
        settle()
        compose.onNodeWithText("Dialled, 4 min 12 s").assertExists()
        shot("messenger_calls")
        compose.onAllNodesWithText("Updates")[0].performClick()
        settle()
        compose.onNodeWithText("New card design").assertExists()
        shot("messenger_updates")
        compose.onAllNodesWithText("Chats")[0].performClick()
        settle()
        compose.onNodeWithContentDescription("New chat").performClick()
        settle()
        shot("messenger_thread")
        chat.dispose()
    }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MessengerReadingTest {
    @get:Rule val compose = createComposeRule()

    private fun chat() = runBlocking {
        FtEngageChat.start("ck_test_x", "https://api.test", storage = MemoryStorage(), http = MessengerServer(), scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined))
    }

    @Test fun theMessengerScreenMarksWhatItIsDrawnIn() {
        val chat = chat()
        lateinit var host: View
        compose.setContent {
            host = LocalView.current
            EngageMessengerScreen(chat)
        }
        compose.runOnIdle { assertTrue(host.engageConversation) }
    }

    @Test fun nothingInTheMessengerActivityIsRead() {
        EngageMessenger.open(RuntimeEnvironment.getApplication(), chat())
        val activity = Robolectric.buildActivity(EngageMessengerActivity::class.java).create().get()
        assertTrue(activity.window.decorView.engageConversation)
        assertNull(readScreen(activity).title)
    }
}
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w1000dp-h700dp-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class MessengerWideTest {
    @get:Rule val compose = createComposeRule()

    @Test fun aTabletShowsTheListAndTheOpenChatSideBySide() {
        val server = MessengerServer()
        val chat = runBlocking { FtEngageChat.start("ck_test_x", "https://api.test", storage = MemoryStorage(), http = server) }
        compose.setContent { EngageMessengerScreen(chat, onClose = {}, dark = false, data = MessengerData(chat, jitter = { 0 })) }
        compose.waitUntil(5_000) { compose.onAllNodesWithText("Transfer not received").fetchSemanticsNodes().isNotEmpty() }
        if (compose.onAllNodesWithText("Skip").fetchSemanticsNodes().isNotEmpty()) compose.onNodeWithText("Skip").performClick()
        compose.onNodeWithText("Nothing selected").assertExists()
        compose.onNodeWithText("Transfer not received").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Nothing selected").assertDoesNotExist()
        compose.onNodeWithText("Transfer not received").assertExists()
        compose.onNodeWithText("Calls").assertExists()
        // Set SHOTS to a folder to keep a picture of the layout.
        System.getenv("SHOTS")?.let { dir ->
            val wmg = Class.forName("android.view.WindowManagerGlobal").getMethod("getInstance").invoke(null)
            @Suppress("UNCHECKED_CAST")
            val views = wmg.javaClass.getDeclaredField("mViews").apply { isAccessible = true }.get(wmg) as List<android.view.View>
            val bitmap = android.graphics.Bitmap.createBitmap(views.first().width, views.first().height, android.graphics.Bitmap.Config.ARGB_8888)
            views.forEach { it.draw(android.graphics.Canvas(bitmap)) }
            java.io.File(dir, "wide.png").outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
        }
    }
}
