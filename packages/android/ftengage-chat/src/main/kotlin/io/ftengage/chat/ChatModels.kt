package io.ftengage.chat

import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** A picture, voice note or PDF in a chat. `key` is empty while it is still uploading. */
data class ChatAttachment(
    val key: String = "",
    val mime: String,
    val size: Int? = null,
    val w: Int? = null,
    val h: Int? = null,
    val durationMs: Int? = null,
    val waveform: List<Int> = emptyList(),
    val thumb: String? = null,
    val name: String? = null,
) {
    fun toJson(): JSONObject = JSONObject().put("key", key).put("mime", mime).apply {
        size?.let { put("size", it) }
        w?.let { put("w", it) }
        h?.let { put("h", it) }
        durationMs?.let { put("durationMs", it) }
        if (waveform.isNotEmpty()) put("waveform", JSONArray(waveform))
        thumb?.let { put("thumb", it) }
        name?.let { put("name", it) }
    }

    companion object {
        fun from(o: JSONObject?): ChatAttachment? = o?.let {
            ChatAttachment(
                key = it.optString("key"),
                mime = it.optString("mime"),
                size = it.optIntOrNull("size"),
                w = it.optIntOrNull("w"),
                h = it.optIntOrNull("h"),
                durationMs = it.optIntOrNull("durationMs"),
                waveform = it.optJSONArray("waveform")?.let { a -> List(a.length()) { i -> a.optInt(i) } } ?: emptyList(),
                thumb = it.optStringOrNull("thumb"),
                name = it.optStringOrNull("name"),
            )
        }
    }
}

/** What a system line is about, so each side words it for itself. */
data class ChatMeta(val event: String, val by: String? = null, val name: String? = null, val rating: Int? = null)

data class ChatMessage(
    val id: String,
    val seq: Int = 0,
    val kind: String = "text",
    val author: String,
    val authorName: String? = null,
    val body: String = "",
    val replyTo: String? = null,
    val attachment: ChatAttachment? = null,
    val masked: Boolean = false,
    val deleted: Boolean = false,
    val meta: ChatMeta? = null,
    val clientId: String? = null,
    val at: String,
    /** Not on the server yet: queued while offline, or uploading. */
    val pending: Boolean = false,
    val failed: Boolean = false,
) {
    val mine get() = author == "customer"
    val isSystem get() = kind == "system" || kind == "rating"
    val time: Date get() = parseTime(at)

    fun toJson(): JSONObject = JSONObject().put("id", id).put("seq", seq).put("kind", kind).put("author", author).put("body", body).put("at", at).apply {
        authorName?.let { put("authorName", it) }
        replyTo?.let { put("replyTo", it) }
        attachment?.let { put("attachment", it.toJson()) }
        if (masked) put("masked", true)
        if (deleted) put("deleted", true)
        meta?.let { m -> put("meta", JSONObject().put("event", m.event).apply { m.by?.let { put("by", it) }; m.name?.let { put("name", it) }; m.rating?.let { put("rating", it) } }) }
        clientId?.let { put("clientId", it) }
    }

    companion object {
        fun from(o: JSONObject): ChatMessage = ChatMessage(
            id = o.optString("id"),
            seq = o.optInt("seq"),
            kind = o.optString("kind", "text"),
            author = o.optString("author", "agent"),
            authorName = o.optStringOrNull("authorName"),
            body = o.optString("body"),
            replyTo = o.optStringOrNull("replyTo"),
            attachment = ChatAttachment.from(o.optJSONObject("attachment")),
            masked = o.optBoolean("masked"),
            deleted = o.optBoolean("deleted"),
            meta = o.optJSONObject("meta")?.let { ChatMeta(it.optString("event"), it.optStringOrNull("by"), it.optStringOrNull("name"), it.optIntOrNull("rating")) },
            clientId = o.optStringOrNull("clientId"),
            at = o.optString("at"),
        )
    }
}

data class ChatCall(val id: String, val status: String, val startedBy: String)

data class ChatConversation(
    val id: String,
    /** bot, queued, agent or ended. An ended chat is locked. */
    val state: String = "bot",
    val agentName: String? = null,
    val lastSeq: Int = 0,
    val customerReadSeq: Int = 0,
    val agentReadSeq: Int = 0,
    val customerDeliveredSeq: Int = 0,
    val endedBy: String? = null,
    val rating: Int? = null,
    val call: ChatCall? = null,
) {
    val ended get() = state == "ended"

    fun toJson(): JSONObject = JSONObject().put("id", id).put("state", state).put("lastSeq", lastSeq).put("customerReadSeq", customerReadSeq)
        .put("agentReadSeq", agentReadSeq).put("customerDeliveredSeq", customerDeliveredSeq).apply {
            agentName?.let { put("agentName", it) }
            endedBy?.let { put("endedBy", it) }
            rating?.let { put("rating", it) }
        }

    companion object {
        fun from(o: JSONObject?): ChatConversation? = o?.takeIf { it.has("id") }?.let {
            ChatConversation(
                id = it.optString("id"),
                state = it.optString("state", "bot"),
                agentName = it.optStringOrNull("agentName"),
                lastSeq = it.optInt("lastSeq"),
                customerReadSeq = it.optInt("customerReadSeq"),
                agentReadSeq = it.optInt("agentReadSeq"),
                customerDeliveredSeq = it.optInt("customerDeliveredSeq"),
                endedBy = it.optStringOrNull("endedBy"),
                rating = it.optIntOrNull("rating"),
                call = it.optJSONObject("call")?.let { c -> ChatCall(c.optString("id"), c.optString("status"), c.optString("startedBy")) },
            )
        }
    }
}

data class ChatTheme(val accent: String? = null, val teamName: String? = null, val avatarUrl: String? = null, val greeting: String = "Hi! How can we help?") {
    fun toJson(): JSONObject = JSONObject().put("greeting", greeting).apply {
        accent?.let { put("accent", it) }
        teamName?.let { put("teamName", it) }
        avatarUrl?.let { put("avatarUrl", it) }
    }

    companion object {
        fun from(o: JSONObject?) = ChatTheme(o?.optStringOrNull("accent"), o?.optStringOrNull("teamName"), o?.optStringOrNull("avatarUrl"), o?.optStringOrNull("greeting") ?: "Hi! How can we help?")
    }
}

data class ChatPoint(val x: Double, val y: Double, val at: Long)

/** Everything a chat screen draws. `status`: loading, ready, paused (trial over, unpaid), off, or offline. */
data class ChatSnapshot(
    val status: String = "loading",
    val theme: ChatTheme = ChatTheme(),
    val dataSaver: Boolean = false,
    val blockScreenshots: Boolean = false,
    val conversation: ChatConversation? = null,
    val messages: List<ChatMessage> = emptyList(),
    val earlier: List<ChatConversation> = emptyList(),
    val agentTyping: String? = null,
    val hasOlder: Boolean = false,
    val error: String? = null,
    /** Screen sharing: `asked` (the team asked to see this app's screen) or `on` (sharing). */
    val screen: String? = null,
    /** Who asked to see the screen. */
    val screenAskedBy: String? = null,
    /** Where the team last pointed on the shared screen, as fractions of its width and height. */
    val point: ChatPoint? = null,
) {
    fun message(id: String?): ChatMessage? = id?.let { i -> messages.firstOrNull { it.id == i } }
}

/** Merges by id, swapping a pending copy for the stored one with the same clientId; stored first, by seq. */
fun mergeChatMessages(a: List<ChatMessage>, b: List<ChatMessage>): List<ChatMessage> {
    val stored = LinkedHashMap<String, ChatMessage>()
    val pending = LinkedHashMap<String, ChatMessage>()
    for (m in a + b) if (m.pending) m.clientId?.let { pending[it] = m } else stored[m.id] = m
    for (m in stored.values) m.clientId?.let { pending.remove(it) }
    return stored.values.sortedBy { it.seq } + pending.values.sortedBy { it.at }
}

internal fun JSONObject.optStringOrNull(k: String): String? = if (has(k) && !isNull(k)) optString(k) else null
internal fun JSONObject.optIntOrNull(k: String): Int? = if (has(k) && !isNull(k)) optInt(k) else null

private fun iso() = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
internal fun nowIso(): String = iso().format(Date())
internal fun parseTime(at: String): Date = runCatching { iso().parse(at) }.getOrNull()
    ?: runCatching { SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.parse(at) }.getOrNull()
    ?: Date()
