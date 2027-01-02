package io.ftengage.chat

import io.ftengage.EngageStorage
import io.ftengage.MemoryStorage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.min
import kotlin.math.pow

/**
 * The customer's chat with the app's team: offline-first (history cached, messages queued and sent when back),
 * live while the screen is open, and light on data (media goes straight to storage, one socket only while visible).
 * Start it with [FtEngageChat.start] and show [io.ftengage.chat.ui.EngageChatScreen].
 */
class FtEngageChat internal constructor(
    internal val api: ChatApi,
    internal val store: EngageStorage,
    internal val liveEndpoint: String?,
    internal val scope: CoroutineScope,
    internal val seal: io.ftengage.SealPolicy = io.ftengage.SealPolicy(),
) {
    private val state = MutableStateFlow(ChatSnapshot())

    /** Everything the chat screen draws; collect it. */
    val snapshot: StateFlow<ChatSnapshot> = state.asStateFlow()

    private class Outgoing(val clientId: String, val kind: String, val body: String, val replyTo: String?, val at: String, val media: Media? = null, val topicId: String? = null, var to: String? = null) {
        class Media(val bytes: ByteArray, val type: String, val extra: ChatAttachment)

        fun toJson(): JSONObject = JSONObject().put("clientId", clientId).put("kind", kind).put("body", body).put("at", at).apply { replyTo?.let { put("replyTo", it) }; topicId?.let { put("topicId", it) }; to?.let { put("to", it) } }

        companion object {
            fun from(o: JSONObject) = Outgoing(o.optString("clientId"), o.optString("kind", "text"), o.optString("body"), o.optStringOrNull("replyTo"), o.optString("at"), topicId = o.optStringOrNull("topicId"), to = o.optStringOrNull("to"))
        }
    }

    private val outbox = ArrayDeque<Outgoing>()
    private var flushing = false
    private var failures = 0
    private var visible = false
    private var disposed = false
    private var focus: String? = null
    private var pinned = false
    private var fresh = false
    /** Moves on each time the chat on screen is changed, so a slow answer for the last one is dropped. */
    private var viewed = 0
    private var draft = "new:${newClientId()}"
    private var link: ChatLink? = null
    private var stopLive: (() -> Unit)? = null
    private var lastTyping = 0L
    private var retryJob: Job? = null
    private var readJob: Job? = null
    private var typingJob: Job? = null
    private val media = HashMap<String, Pair<String, Long>>()

    companion object {
        private const val EVENTS = "subscription (\$c: ID!, \$s: Int) { chatEvents(conversationId: \$c, since: \$s) }"
        private const val TYPING = "mutation (\$c: ID!, \$t: Boolean!) { chatTyping(conversationId: \$c, typing: \$t) }"

        /** Starts chat with its own key from the console (Support → Settings → Chat). It shows cached history at once. */
        suspend fun start(
            chatKey: String,
            endpoint: String,
            liveEndpoint: String? = null,
            storage: EngageStorage = MemoryStorage(),
            installId: String? = null,
            userId: String? = null,
            userHash: String? = null,
            userHashExpiresAt: Long? = null,
            http: ChatHttp? = null,
            scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
            seal: io.ftengage.SealPolicy = io.ftengage.SealPolicy(),
            deviceSecret: String? = null,
        ): FtEngageChat {
            require(http == null || !seal.required) { "A custom ChatHttp cannot be sealed: leave http out when sealing is required." }
            val install = installId ?: storage.get("chat.install") ?: "inst_${newClientId()}".also { storage.set("chat.install", it) }
            val api = ChatApi(endpoint, chatKey, install, userId?.let { Triple(it, userHash, userHashExpiresAt) }, http ?: SealedChatHttp(OkHttpChatHttp(), endpoint, seal), deviceSecret = deviceSecret ?: if (installId == null) io.ftengage.keptDeviceSecret(storage) else io.ftengage.storedDeviceSecret(storage))
            api.notify = storage.get("chat.notify") != "0"
            return FtEngageChat(api, storage, liveEndpoint, scope, seal).apply {
                state.value = state.value.copy(notify = api.notify)
                loadCache()
                refresh()
            }
        }

        /** Starts chat with history and unsent messages kept in the app's SharedPreferences, so they survive restarts. */
        suspend fun start(
            context: android.content.Context,
            chatKey: String,
            endpoint: String,
            liveEndpoint: String? = null,
            userId: String? = null,
            userHash: String? = null,
            userHashExpiresAt: Long? = null,
            seal: io.ftengage.SealPolicy = io.ftengage.SealPolicy(),
        ): FtEngageChat = start(chatKey, endpoint, liveEndpoint, io.ftengage.SharedPreferencesStorage(context.applicationContext), userId = userId, userHash = userHash, userHashExpiresAt = userHashExpiresAt, seal = seal)

        internal fun newClientId() = UUID.randomUUID().toString()
    }

    private fun update(change: (ChatSnapshot) -> ChatSnapshot) {
        state.value = change(state.value)
        saveCache()
    }

    /** What is kept on the device belongs to whoever was signed in when it was written. */
    private fun forgetOthers() {
        val owner = store.get("chat.owner")
        val user = api.userId.orEmpty()
        if (owner == user) return
        if (!owner.isNullOrEmpty()) {
            store.set("chat.cache", null)
            store.set("chat.outbox", null)
        }
        store.set("chat.owner", user)
    }

    private fun loadCache() {
        forgetOthers()
        store.get("chat.outbox")?.let { raw -> runCatching { JSONArray(raw) }.getOrNull()?.let { a -> repeat(a.length()) { outbox += Outgoing.from(a.getJSONObject(it)) } } }
        val cache = store.get("chat.cache")?.let { runCatching { JSONObject(it) }.getOrNull() }
        state.value = if (cache != null) {
            val msgs = cache.optJSONArray("messages")?.let { a -> List(a.length()) { ChatMessage.from(a.getJSONObject(it)) } } ?: emptyList()
            val earlier = cache.optJSONArray("earlier")?.let { a -> List(a.length()) { ChatConversation.from(a.getJSONObject(it))!! } } ?: emptyList()
            // The conversation first: it says what is waiting for it.
            state.value = state.value.copy(conversation = ChatConversation.from(cache.optJSONObject("conversation")), earlier = earlier, theme = ChatTheme.from(cache.optJSONObject("theme")))
            state.value.copy(messages = mergeChatMessages(msgs, pendingMessages()))
        } else {
            state.value.copy(messages = pendingMessages())
        }
    }

    private fun saveCache() {
        val s = state.value
        val o = JSONObject().put("theme", s.theme.toJson())
            .put("earlier", JSONArray(s.earlier.map { it.toJson() }))
            .put("messages", JSONArray(s.messages.filter { !it.pending }.takeLast(200).map { it.toJson() }))
        s.conversation?.let { o.put("conversation", it.toJson()) }
        store.set("chat.cache", o.toString())
    }

    private fun saveOutbox() = store.set("chat.outbox", JSONArray(outbox.filter { it.media == null }.map { it.toJson() }).toString())

    /** Where a message written now belongs. */
    private fun target(): String {
        val c = state.value.conversation
        if (c != null && !c.ended) return c.id
        return if (c == null && pinned) focus ?: draft else draft
    }

    private fun here(to: String?) = to == null || to == target() || (to.startsWith("new:") && state.value.conversation == null && !pinned)

    private fun pendingMessages(shows: (String?) -> Boolean = ::here) = outbox.filter { shows(it.to) }.map { o ->
        ChatMessage(id = o.clientId, kind = o.kind, author = "customer", body = o.body, replyTo = o.replyTo, attachment = o.media?.extra?.copy(key = ""), clientId = o.clientId, at = o.at, pending = true, failed = failures > 0)
    }

    private fun fail(e: Throwable) = update { it.copy(status = if (e is ChatPaused) (if (e.state == "off") "off" else "paused") else "offline") }

    /** Opens the session, catches up on what is new, and sends anything queued. */
    suspend fun refresh() {
        val seen = viewed
        try {
            val s = api.open().json
            if (s.optString("state") == "paused") {
                update { it.copy(status = "paused", theme = ChatTheme.from(s.optJSONObject("theme"))) }
                return
            }
            val all = s.optJSONArray("conversations")?.let { a -> List(a.length()) { ChatConversation.from(a.getJSONObject(it))!! } } ?: emptyList()
            val known = state.value.conversation?.takeIf { !it.ended }
            val current = if (pinned) all.firstOrNull { it.id == focus } ?: state.value.conversation else known ?: all.firstOrNull { !it.ended && !fresh }
            val earlier = all.filter { it.ended && it.id != current?.id }
            val options = s.optJSONObject("options")
            update { it.copy(status = "ready", theme = ChatTheme.from(s.optJSONObject("theme")), dataSaver = options?.optBoolean("dataSaver") ?: false, blockScreenshots = options?.optBoolean("blockScreenshots") ?: false, earlier = earlier.ifEmpty { it.earlier }, error = null) }
            if (current != null && seen == viewed) {
                val since = state.value.conversation?.takeIf { it.id == current.id }?.lastSeq ?: 0
                val page = try {
                    api.messages(current.id, since = since)
                } catch (e: ChatProblem) {
                    if (e.message != "history_off") throw e
                    JSONObject()
                }
                val reread = if (since > 0) reactionsReread(current.id, since) else emptyList()
                val got = page.optJSONArray("messages")?.let { a -> List(a.length()) { ChatMessage.from(a.getJSONObject(it)) } } ?: emptyList()
                if (seen == viewed) update { it.copy(conversation = ChatConversation.from(page.optJSONObject("conversation")) ?: current, messages = mergeChatMessages(if (since > 0) it.messages else emptyList(), reread + got + pendingMessages()), hasOlder = if (since == 0) (got.firstOrNull()?.seq ?: 1) > 1 else it.hasOlder) }
            }
            if (visible) goLive()
            flush()
        } catch (e: Exception) {
            fail(e)
        }
    }

    /** A reaction changes a message already held, which asking for newer ones never brings back. */
    private suspend fun reactionsReread(conversationId: String, held: Int): List<ChatMessage> {
        if (state.value.messages.none { it.reactions != null }) return emptyList()
        val page = runCatching { api.messages(conversationId, before = held + 1) }.getOrNull() ?: return emptyList()
        return page.optJSONArray("messages")?.let { a -> List(a.length()) { ChatMessage.from(a.getJSONObject(it)) } } ?: emptyList()
    }

    private fun replace(next: ChatMessage) = update { s -> s.copy(messages = s.messages.map { if (it.id == next.id) next else it }) }

    /** Puts the customer's reaction on a message, or takes it off with null. Shown at once and put back if refused. */
    suspend fun react(messageId: String, emoji: String?): Boolean {
        val before = state.value.messages.firstOrNull { it.id == messageId } ?: return false
        if (before.pending || before.failed) return false
        replace(before.copy(reactions = listOfNotNull(emoji?.let { ChatReaction(it, "customer") }) + before.reactions.orEmpty().filter { it.by != "customer" }))
        return try {
            val path = "/v1/chat/messages/${java.net.URLEncoder.encode(messageId, "UTF-8")}/reaction"
            val out = api.call(if (emoji == null) "DELETE" else "PUT", path, emoji?.let { JSONObject().put("emoji", it) })
            out.optJSONObject("message")?.let { replace(ChatMessage.from(it)) }
            true
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            replace(before)
            false
        }
    }

    /** Call when the chat screen appears: connects the live socket and marks messages read. */
    fun show() {
        visible = true
        scope.launch { refresh() }
        seen()
    }

    /** Call when the chat screen goes away: the socket closes; push brings the person back. */
    fun hide() {
        visible = false
        if (state.value.screen == "on") return
        stopLive?.invoke()
        stopLive = null
    }

    private val wantLive get() = visible || state.value.screen == "on"

    private fun goLive() {
        val c = state.value.conversation ?: return
        if (liveEndpoint == null || c.ended || stopLive != null) return
        val l = link ?: ChatLink(liveEndpoint, seal) { api.token }.also { link = it }
        stopLive = l.subscribe(EVENTS, JSONObject().put("c", c.id).put("s", c.lastSeq), onEnd = {
            scope.launch {
                stopLive = null
                link = null
                delay(3000)
                if (wantLive && !disposed) goLive()
            }
        }) { data -> data.optJSONObject("chatEvents")?.let { e -> scope.launch { onEvent(e) } } }
    }

    internal fun onEvent(e: JSONObject) {
        when (e.optString("type")) {
            "sync" -> update { s ->
                val msgs = e.optJSONArray("messages")?.let { a -> List(a.length()) { ChatMessage.from(a.getJSONObject(it)) } } ?: emptyList()
                s.copy(conversation = ChatConversation.from(e.optJSONObject("conversation")) ?: s.conversation, messages = mergeChatMessages(s.messages, msgs))
            }
            "message" -> {
                val m = ChatMessage.from(e.optJSONObject("message") ?: return)
                // A change to a message older than the loaded window would show out of place.
                val oldest = state.value.messages.firstOrNull()?.seq ?: 0
                if (state.value.hasOlder && oldest > 0 && m.seq < oldest) return
                update { s ->
                    val c = s.conversation
                    s.copy(messages = mergeChatMessages(s.messages, listOf(m)), agentTyping = if (m.author == "agent" || m.author == "bot") null else s.agentTyping, conversation = if (c != null && m.seq > c.lastSeq) c.copy(lastSeq = m.seq) else c)
                }
                if (visible) seen()
            }
            "cursor" -> update { s ->
                s.copy(conversation = s.conversation?.let { c -> c.copy(customerDeliveredSeq = e.optInt("customerDeliveredSeq", c.customerDeliveredSeq), customerReadSeq = e.optInt("customerReadSeq", c.customerReadSeq), agentReadSeq = e.optInt("agentReadSeq", c.agentReadSeq)) })
            }
            "typing" -> {
                typingJob?.cancel()
                val on = e.optBoolean("on")
                update {
                    val c = it.conversation
                    val who = if (c == null || c.state == "bot") "AI assistant" else c.agentName ?: "The team"
                    it.copy(agentTyping = if (on) e.optStringOrNull("name") ?: who else null)
                }
                if (on) typingJob = scope.launch {
                    delay(6000)
                    update { it.copy(agentTyping = null) }
                }
            }
            "conversation" -> {
                val c = ChatConversation.from(e.optJSONObject("conversation")) ?: return
                update {
                    val handedOver = it.conversation != null && it.conversation.state != c.state
                    it.copy(conversation = c, screen = if (c.ended) null else it.screen, agentTyping = if (handedOver) null else it.agentTyping)
                }
                if (c.ended) hide()
            }
            "screen" -> onScreen(e.optString("action"), e.optString("data"))
        }
    }

    private fun queue(o: Outgoing) {
        outbox += o
        saveOutbox()
        update { it.copy(messages = mergeChatMessages(it.messages, pendingMessages())) }
        scope.launch { flush() }
    }

    /** Sends text. Works offline: it shows at once with a clock and goes when the network is back. */
    /** A [topicId] from the project's topics places the chat the message opens. */
    fun send(text: String, replyTo: String? = null, topicId: String? = null) {
        val body = text.trim()
        if (body.isEmpty() || state.value.conversation?.ended == true) return
        queue(Outgoing(newClientId(), "text", body, replyTo, nowIso(), topicId = topicId, to = target()))
    }

    /** Sends a picture, voice note or PDF that the screen already compressed. */
    fun sendMedia(kind: String, bytes: ByteArray, type: String, extra: ChatAttachment, caption: String = "", replyTo: String? = null) {
        if (state.value.conversation?.ended == true) return
        queue(Outgoing(newClientId(), kind, caption.trim(), replyTo, nowIso(), Outgoing.Media(bytes, type, extra), to = target()))
    }

    private fun onScreen(action: String, data: String) {
        when (action) {
            "ask" -> update { it.copy(screen = "asked", screenAskedBy = data.ifEmpty { null }) }
            "on" -> update { it.copy(screen = "on") }
            "declined", "stopped" -> {
                update { it.copy(screen = null, point = null, highlight = null) }
                if (!visible) hide()
            }
            "withdrawn" -> {
                update { it.copy(screen = null, point = null, highlight = null) }
                if (!visible) hide()
            }
            "highlight" -> {
                val v = data.split(",").mapNotNull { it.toDoubleOrNull() }
                if (v.size == 4) update { it.copy(highlight = ChatHighlight(v[0], v[1], v[2], v[3])) }
            }
            "clear" -> update { it.copy(highlight = null, point = null) }
            "agent_on" -> scope.launch { viewingAgentScreen() }
            "agent_frame" -> if (data.startsWith("data:image/")) update { it.copy(agentFrame = data, agentSharing = true) }
            "agent_off" -> update { it.copy(agentFrame = null, agentSharing = false) }
            "point" -> {
                val xy = data.split(",").mapNotNull { it.toDoubleOrNull() }
                if (xy.size == 2) update { it.copy(point = ChatPoint(xy[0], xy[1], System.currentTimeMillis())) }
            }
        }
    }

    /** Answers the team's ask to see this app's screen. Only the app is shared, masked like replay, never the phone. */
    suspend fun answerScreenShare(accept: Boolean) = answerScreenShare(accept, emptyList())

    /** As [answerScreenShare], also saying what the team may draw on this screen (`point`, `highlight`). */
    suspend fun answerScreenShare(accept: Boolean, tools: List<String>) {
        val c = state.value.conversation ?: return
        if (state.value.screen != "asked") return
        update { it.copy(screen = if (accept) "on" else null) }
        try {
            api.call("POST", "/v1/chat/screen", JSONObject().put("conversationId", c.id).put("action", if (accept) "accept" else "decline").apply { if (accept && tools.isNotEmpty()) put("tools", JSONArray(tools)) })
            if (accept) goLive()
        } catch (e: Exception) {
            update { it.copy(screen = null) }
        }
    }

    /** Clears the foul language notice after the customer has seen it. */
    fun dismissConduct() {
        if (state.value.conduct != null) update { it.copy(conduct = null) }
    }

    /** Stops sharing the screen; the team sees how long it lasted. */
    suspend fun stopScreenShare() {
        val c = state.value.conversation ?: return
        if (state.value.screen == null) return
        update { it.copy(screen = null, point = null, highlight = null) }
        if (!visible) hide()
        runCatching { api.call("POST", "/v1/chat/screen", JSONObject().put("conversationId", c.id).put("action", "stop")) }
    }

    /** Sends one masked frame while sharing (`data:image/jpeg;base64,…`). Never throws; false when it was not taken. */
    suspend fun sendScreenFrame(dataUrl: String): Boolean {
        val c = state.value.conversation ?: return false
        if (state.value.screen != "on") return false
        return try {
            api.call("POST", "/v1/chat/screen/frame", JSONObject().put("conversationId", c.id).put("frame", dataUrl))
            true
        } catch (e: ChatProblem) {
            if (e.status == 409) update { it.copy(screen = null) }
            false
        } catch (e: Exception) {
            false
        }
    }

    /** The server will never take this message (too long, chat ended, bad reply): drop it rather than retry forever. */
    private fun permanent(status: Int) = status in 400..499 && status !in setOf(401, 402, 408, 429)

    /** A reply to a message that was still sending points at its stored copy; anything else not stored is dropped. */
    private fun storedId(id: String?): String? = id?.let { i -> state.value.messages.firstOrNull { !it.pending && (it.id == i || it.clientId == i) }?.id }

    private suspend fun flush() {
        if (flushing || state.value.status == "paused" || state.value.status == "off") return
        flushing = true
        try {
            while (outbox.isNotEmpty()) {
                val o = outbox.first()
                val shown = state.value.conversation
                val to = o.to
                var conversationId = when {
                    to == null -> shown?.takeIf { !it.ended }?.id
                    to.startsWith("new:") || (to == shown?.id && shown.ended) -> null
                    else -> to
                }
                val body = o.toJson().apply {
                    remove("at")
                    remove("to")
                    remove("replyTo")
                    storedId(o.replyTo)?.let { put("replyTo", it) }
                }
                o.media?.let { m ->
                    var sending = true
                    val (conv, key) = try {
                        api.upload(conversationId, o.kind, m.type, m.bytes) { sent ->
                            // Steps of five, so a large file does not redraw the chat for every packet.
                            val next = ChatUpload(o.clientId, (sent * 100L / m.bytes.size).toInt() / 5 * 5)
                            scope.launch { if (sending && state.value.upload != next) update { it.copy(upload = next) } }
                        }
                    } finally {
                        sending = false
                        if (state.value.upload != null) update { it.copy(upload = null) }
                    }
                    conversationId = conv
                    body.put("attachment", m.extra.copy(key = key, size = m.bytes.size).toJson())
                }
                conversationId?.let { body.put("conversationId", it) }
                if (conversationId == null) o.topicId?.let { body.put("topicId", it) }
                val page = try {
                    api.call("POST", "/v1/chat/messages", body)
                } catch (e: ChatProblem) {
                    // The team ended that chat while this waited: it starts the next one.
                    if (e.message == "chat_ended" && conversationId != null) {
                        o.to = "new:${o.clientId}"
                        saveOutbox()
                        continue
                    }
                    if (!permanent(e.status)) throw e
                    outbox.removeFirst()
                    saveOutbox()
                    update { s -> s.copy(error = e.message, messages = s.messages.filter { it.clientId != o.clientId || !it.pending }) }
                    if (e.status == 409) scope.launch { refresh() }
                    continue
                }
                val onScreen = here(o.to)
                outbox.removeFirst()
                val conv = ChatConversation.from(page.optJSONObject("conversation"))
                // What was queued behind it for the same new chat follows it there.
                if (conv != null && o.to?.startsWith("new:") == true) {
                    outbox.filter { it.to == o.to }.forEach { it.to = conv.id }
                    if (draft == o.to) draft = "new:${newClientId()}"
                }
                saveOutbox()
                if (!onScreen) continue
                val fresh = state.value.conversation?.id != conv?.id
                val msgs = page.optJSONArray("messages")?.let { a -> List(a.length()) { ChatMessage.from(a.getJSONObject(it)) } } ?: emptyList()
                val conduct = ChatConduct.from(page.optJSONObject("conduct"))
                update { it.copy(conversation = conv ?: it.conversation, messages = mergeChatMessages(if (fresh) pendingMessages { it == null || it == conv?.id } else it.messages, msgs), status = if (it.status == "offline") "ready" else it.status, conduct = conduct ?: it.conduct) }
                if (fresh && visible) goLive()
            }
            failures = 0
        } catch (e: ChatPaused) {
            fail(e)
        } catch (e: Exception) {
            failures += 1
            update { it.copy(status = "offline", messages = mergeChatMessages(it.messages, pendingMessages())) }
            retryJob?.cancel()
            val wait = min(60_000.0, 1000 * 2.0.pow(failures)).toLong()
            retryJob = scope.launch {
                delay(wait)
                if (!disposed) refresh()
            }
        } finally {
            flushing = false
        }
    }

    /** The customer's "Chat notifications" switch, kept on this device. Off: replies do not push to this phone. */
    fun setNotifications(on: Boolean) {
        store.set("chat.notify", if (on) "1" else "0")
        api.notify = on
        update { it.copy(notify = on) }
        scope.launch { runCatching { api.open(force = true) } }
    }

    /** Call as the person types; the team sees "typing", at most one signal every 3 seconds. */
    fun typing() {
        val c = state.value.conversation ?: return
        val l = link ?: return
        if (c.ended || System.currentTimeMillis() - lastTyping < 3000) return
        lastTyping = System.currentTimeMillis()
        l.send(TYPING, JSONObject().put("c", c.id).put("t", true))
    }

    /** Marks everything shown as read (the screen is open and scrolled to the newest message). */
    fun seen() {
        val c = state.value.conversation ?: return
        val last = state.value.messages.filter { !it.pending && !it.mine }.maxOfOrNull { it.seq } ?: 0
        if (last <= c.customerReadSeq) return
        readJob?.cancel()
        readJob = scope.launch {
            delay(1000)
            runCatching { api.call("POST", "/v1/chat/read", JSONObject().put("conversationId", c.id).put("seq", last)) }
        }
    }

    private suspend fun act(path: String, extra: JSONObject = JSONObject()) {
        val c = state.value.conversation ?: return
        try {
            val out = api.call("POST", path, extra.put("conversationId", c.id))
            ChatConversation.from(out.optJSONObject("conversation"))?.let { conv -> update { it.copy(conversation = conv) } }
        } catch (e: Exception) {
            update { it.copy(error = e.message) }
        }
    }

    suspend fun talkToPerson() = act("/v1/chat/handoff")
    suspend fun end() = act("/v1/chat/end")
    suspend fun rate(rating: Int, comment: String? = null) = act("/v1/chat/rating", JSONObject().put("rating", rating).apply { if (!comment.isNullOrBlank()) put("comment", comment) })

    /** Tells the team about a screenshot or screen recording (`screenshot`, `recording_started`, `recording_stopped`). */
    suspend fun captured(event: String) = act("/v1/chat/capture", JSONObject().put("event", event))

    /** Leaves an ended chat behind; the next message starts a new one. */
    fun startNewChat() {
        val c = state.value.conversation?.takeIf { it.ended } ?: return
        viewed++
        draft = "new:${newClientId()}"
        update { it.copy(earlier = listOf(c) + it.earlier.filter { e -> e.id != c.id }, conversation = null, messages = emptyList()) }
    }

    suspend fun remove(messageId: String) {
        try {
            api.call("DELETE", "/v1/chat/messages/${java.net.URLEncoder.encode(messageId, "UTF-8")}")
        } catch (e: Exception) {
            update { it.copy(error = e.message) }
        }
    }

    suspend fun loadOlder() {
        val s = state.value
        val c = s.conversation ?: return
        val first = s.messages.firstOrNull { !it.pending } ?: return
        if (!s.hasOlder) return
        val page = runCatching { api.messages(c.id, before = first.seq) }.getOrNull() ?: return
        val msgs = page.optJSONArray("messages")?.let { a -> List(a.length()) { ChatMessage.from(a.getJSONObject(it)) } } ?: emptyList()
        update { it.copy(messages = mergeChatMessages(msgs, it.messages), hasOlder = page.optBoolean("more")) }
    }

    /** A 15-minute link to a picture or voice note, cached while it is valid. */
    suspend fun mediaUrl(key: String): String? {
        if (key.isEmpty()) return null
        media[key]?.takeIf { it.second > System.currentTimeMillis() }?.let { return it.first }
        val url = runCatching { api.mediaUrl(key) }.getOrNull() ?: return null
        media[key] = url to System.currentTimeMillis() + 12 * 60_000
        return url
    }

    internal suspend fun reopen() {
        runCatching { api.open(force = true) }.onSuccess { refresh() }
    }

    private fun switchTo(next: ChatConversation?) {
        viewed++
        stopLive?.invoke()
        stopLive = null
        update { it.copy(conversation = next, messages = if (next == null) pendingMessages() else emptyList(), hasOlder = false, agentTyping = null) }
    }

    /** Shows one past or open chat (the messenger's list was tapped). */
    suspend fun view(conversationId: String) {
        focus = conversationId
        pinned = true
        fresh = false
        if (state.value.conversation?.id == conversationId) return refresh()
        switchTo(null)
        try {
            val page = api.messages(conversationId)
            val conv = ChatConversation.from(page.optJSONObject("conversation")) ?: return
            if (focus != conversationId) return
            switchTo(conv)
            val msgs = page.optJSONArray("messages")?.let { a -> List(a.length()) { ChatMessage.from(a.getJSONObject(it)) } } ?: emptyList()
            update { it.copy(status = "ready", messages = mergeChatMessages(msgs, pendingMessages()), hasOlder = (msgs.firstOrNull()?.seq ?: 1) > 1) }
            if (visible) {
                seen()
                goLive()
            }
        } catch (e: Exception) {
            fail(e)
        }
    }

    /** A blank thread: the next message starts a new chat. */
    fun openNewConversation() {
        focus = null
        pinned = false
        fresh = true
        draft = "new:${newClientId()}"
        switchTo(null)
    }

    internal fun leaveView() {
        pinned = false
        fresh = false
    }

    /** The customer offers to show this app's screen; `tools` is what the team may draw on it. */
    suspend fun shareScreen(tools: List<String> = emptyList()) {
        val c = state.value.conversation ?: return
        if (c.ended || state.value.screen == "on") return
        if (state.value.screen != "asked") {
            try {
                api.call("POST", "/v1/chat/screen", JSONObject().put("conversationId", c.id).put("action", "offer"))
            } catch (e: Exception) {
                update { it.copy(error = "screen_offer_failed") }
                return
            }
            update { it.copy(screen = "asked") }
        }
        answerScreenShare(true, tools)
    }

    private suspend fun viewingAgentScreen() {
        val c = state.value.conversation ?: return
        update { it.copy(agentSharing = true) }
        runCatching { api.call("POST", "/v1/chat/screen", JSONObject().put("conversationId", c.id).put("action", "viewing")) }
    }

    /** Stops timers and the socket; call when the app no longer needs chat (tests, sign-out). */
    fun dispose() {
        hide()
        disposed = true
        scope.cancel()
    }
}
