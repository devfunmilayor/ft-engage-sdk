package io.ftengage.chat

import android.graphics.Bitmap
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import io.ftengage.MemoryStorage
import io.ftengage.chat.ui.EngageChatScreen
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

private class DemoServer : ChatHttp {
    var ended = false
    var rated = 0

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> {
        val path = url.substringAfter("https://api.test").substringBefore("?")
        if (path == "/v1/chat/end") ended = true
        if (path == "/v1/chat/rating") rated = JSONObject(body!!).optInt("rating")
        val now = System.currentTimeMillis()
        fun at(min: Int) = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", java.util.Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone("UTC") }.format(java.util.Date(now - min * 60_000L))
        val conv = JSONObject().put("id", "c1").put("state", if (ended) "ended" else "agent").put("agentName", "Ada").put("lastSeq", 7).put("customerReadSeq", 7).put("agentReadSeq", 6).put("customerDeliveredSeq", 7)
        if (ended) conv.put("endedBy", "customer")
        if (rated > 0) conv.put("rating", rated)
        val wave = JSONArray((0 until 48).map { 10 + (it * 37) % 90 })
        val msgs = JSONArray()
            .put(JSONObject().put("id", "m1").put("seq", 1).put("kind", "text").put("author", "customer").put("body", "Hi, my transfer to GTBank failed but I was debited").put("at", at(14)))
            .put(JSONObject().put("id", "m2").put("seq", 2).put("kind", "text").put("author", "bot").put("body", "Sorry about that. Let me get someone from the team for you.").put("at", at(13)))
            .put(JSONObject().put("id", "m3").put("seq", 3).put("kind", "system").put("author", "system").put("meta", JSONObject().put("event", "joined").put("name", "Ada")).put("at", at(12)))
            .put(JSONObject().put("id", "m4").put("seq", 4).put("kind", "text").put("author", "agent").put("authorName", "Ada").put("body", "Hello! I can see the transfer. Can you confirm the amount?").put("at", at(11)))
            .put(JSONObject().put("id", "m5").put("seq", 5).put("kind", "text").put("author", "customer").put("body", "₦25,000. My card is •••• 1111").put("masked", true).put("replyTo", "m4").put("at", at(9)))
            .put(JSONObject().put("id", "m6").put("seq", 6).put("kind", "voice").put("author", "customer").put("attachment", JSONObject().put("key", "k").put("mime", "audio/mp4").put("durationMs", 14000).put("waveform", wave)).put("at", at(8)))
            .put(JSONObject().put("id", "m7").put("seq", 7).put("kind", "system").put("author", "system").put("meta", JSONObject().put("event", "screenshot").put("by", "customer")).put("at", at(6)))
        return 200 to when (path) {
            "/v1/chat/session" -> JSONObject().put("token", "t").put("expiresAt", "2099-01-01T00:00:00.000Z").put("state", "trial").put("theme", JSONObject().put("teamName", "Acme Support").put("accent", "#0E7C66")).put("options", JSONObject()).put("conversations", JSONArray().put(conv)).toString()
            else -> JSONObject().put("conversation", conv).put("messages", msgs).toString()
        }
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray) = 200
}

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w393dp-h852dp-xxhdpi")
class ChatScreenTest {
    @get:Rule val compose = createComposeRule()

    private fun start(server: DemoServer) = runBlocking {
        FtEngageChat.start("ck_test_x", "https://api.test", storage = MemoryStorage(), http = server, scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate))
    }

    private fun settle(ms: Long = 1500) {
        compose.mainClock.autoAdvance = false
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
        val base = views.first()
        val bitmap = Bitmap.createBitmap(base.width, base.height, Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(bitmap)
        views.forEachIndexed { i, v ->
            if (i > 0) canvas.drawColor(0x52000000)
            val at = IntArray(2).also { v.getLocationOnScreen(it) }
            canvas.save()
            canvas.translate(at[0].toFloat(), at[1].toFloat())
            v.draw(canvas)
            canvas.restore()
        }
        File(dir, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test fun anOpenChatShowsTheTeamQuotesTicksAndCaptureLines() {
        val chat = start(DemoServer())
        chat.onEvent(JSONObject().put("type", "typing").put("on", true).put("name", "Ada"))
        compose.mainClock.autoAdvance = false
        compose.setContent { EngageChatScreen(chat, onBack = {}, dark = false) }
        settle()
        compose.onAllNodesWithText("Ada")[0].assertIsDisplayed()
        compose.onNodeWithText("Ada is typing…").assertIsDisplayed()
        compose.onNodeWithText("You took a screenshot").assertIsDisplayed()
        compose.onNodeWithText("₦25,000. My card is •••• 1111").assertIsDisplayed()
        shot("android_chat_light")
        chat.dispose()
    }

    @Test fun darkMode() {
        val chat = start(DemoServer())
        compose.mainClock.autoAdvance = false
        compose.setContent { EngageChatScreen(chat, onBack = {}, dark = true) }
        settle()
        compose.onAllNodesWithText("Ada")[0].assertIsDisplayed()
        compose.onNodeWithText("Online").assertIsDisplayed()
        compose.onNodeWithContentDescription("More").performClick()
        settle()
        compose.onNodeWithText("Chat notifications").assertIsDisplayed()
        compose.onNodeWithText("Chat notifications").performClick()
        settle()
        assertEquals(false, chat.snapshot.value.notify)
        shot("android_chat_dark")
        chat.dispose()
    }

    @Test fun endingLocksTheChatAndAsksForARating() {
        val server = DemoServer()
        val chat = start(server)
        compose.mainClock.autoAdvance = false
        compose.setContent { EngageChatScreen(chat, onBack = {}, dark = false) }
        settle()
        shot("android_chat_before_end")
        runBlocking { chat.end() }
        settle()
        compose.onNodeWithText("This chat has ended.").assertExists()
        compose.onNodeWithText("Start a new chat").assertExists()
        compose.onNodeWithText("How was this chat?").assertIsDisplayed()
        shot("android_chat_rating")
        compose.onNodeWithContentDescription("Loved it").performClick()
        settle(600)
        shot("android_chat_rating_picked")
        compose.onNodeWithText("Send").performClick()
        settle(600)
        assertEquals(5, server.rated)
        settle(2500)
        shot("android_chat_ended")
        chat.dispose()
    }
}
