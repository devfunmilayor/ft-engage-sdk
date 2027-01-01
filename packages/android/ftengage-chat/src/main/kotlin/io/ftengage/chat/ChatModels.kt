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
data class ChatMeta(val event: String, val by: String? = null, val name: String? = null, val rating: Int? = null, val avatarUrl: String? = null, val seconds: Int? = null, val callId: String? = null, val callStatus: String? = null, val callReason: String? = null) {
    /** What the call card says, from the customer's side. */
    val callTitle: String
        get() = when {
            callStatus != "missed" -> "Voice call"
            callReason == "declined" -> "Call declined"
            by != "customer" -> "Missed call"
            callReason == "cancelled" -> "Call cancelled"
            else -> "Call not answered"
        }

    /** Only a call the customer did not get to is marked in the warning colour. */
    val callAlert: Boolean get() = callStatus == "missed" && by != "customer" && callReason != "declined"
}

/** The reactions a message can take. The server refuses any other. */
val chatReactions = listOf("👍", "❤️", "😂", "😮", "😢", "🙏")

/** One side's reaction to a message: `customer` or `agent`. */
data class ChatReaction(val emoji: String, val by: String)

data class ChatMessage(
    val id: String,
    val seq: Int = 0,
    val kind: String = "text",
    val author: String,
    val authorName: String? = null,
    /** The rep's photo, when they have one. */
    val authorAvatarUrl: String? = null,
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
    /** Null while the company has reactions off. */
    val reactions: List<ChatReaction>? = null,
) {
    val myReaction get() = reactions?.firstOrNull { it.by == "customer" }?.emoji
    val mine get() = author == "customer"
    val isSystem get() = kind == "system" || kind == "rating"
    val time: Date get() = parseTime(at)

    fun toJson(): JSONObject = JSONObject().put("id", id).put("seq", seq).put("kind", kind).put("author", author).put("body", body).put("at", at).apply {
        authorName?.let { put("authorName", it) }
        authorAvatarUrl?.let { put("authorAvatarUrl", it) }
        replyTo?.let { put("replyTo", it) }
        attachment?.let { put("attachment", it.toJson()) }
        if (masked) put("masked", true)
        if (deleted) put("deleted", true)
        meta?.let { m -> put("meta", JSONObject().put("event", m.event).apply { m.by?.let { put("by", it) }; m.name?.let { put("name", it) }; m.rating?.let { put("rating", it) }; m.avatarUrl?.let { put("avatarUrl", it) }; m.seconds?.let { put("seconds", it) }; m.callId?.let { put("callId", it) }; m.callStatus?.let { put("callStatus", it) }; m.callReason?.let { put("callReason", it) } }) }
        clientId?.let { put("clientId", it) }
        reactions?.let { all -> put("reactions", JSONArray(all.map { JSONObject().put("emoji", it.emoji).put("by", it.by) })) }
    }

    companion object {
        fun from(o: JSONObject): ChatMessage = ChatMessage(
            id = o.optString("id"),
            seq = o.optInt("seq"),
            kind = o.optString("kind", "text"),
            author = o.optString("author", "agent"),
            authorName = o.optStringOrNull("authorName"),
            authorAvatarUrl = o.optStringOrNull("authorAvatarUrl"),
            body = o.optString("body"),
            replyTo = o.optStringOrNull("replyTo"),
            attachment = ChatAttachment.from(o.optJSONObject("attachment")),
            masked = o.optBoolean("masked"),
            deleted = o.optBoolean("deleted"),
            meta = o.optJSONObject("meta")?.let { ChatMeta(it.optString("event"), it.optStringOrNull("by"), it.optStringOrNull("name"), it.optIntOrNull("rating"), it.optStringOrNull("avatarUrl"), it.optIntOrNull("seconds"), it.optStringOrNull("callId"), it.optStringOrNull("callStatus"), it.optStringOrNull("callReason")) },
            clientId = o.optStringOrNull("clientId"),
            at = o.optString("at"),
            reactions = o.optJSONArray("reactions")?.let { a -> List(a.length()) { i -> a.getJSONObject(i).let { ChatReaction(it.optString("emoji"), it.optString("by")) } } },
        )
    }
}

data class ChatCall(val id: String, val status: String, val startedBy: String)

data class ChatConversation(
    val id: String,
    /** bot, queued, agent or ended. An ended chat is locked. */
    val state: String = "bot",
    val agentName: String? = null,
    /** The rep's photo, when they have one. */
    val agentAvatarUrl: String? = null,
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
            agentAvatarUrl?.let { put("agentAvatarUrl", it) }
            endedBy?.let { put("endedBy", it) }
            rating?.let { put("rating", it) }
        }

    companion object {
        fun from(o: JSONObject?): ChatConversation? = o?.takeIf { it.has("id") }?.let {
            ChatConversation(
                id = it.optString("id"),
                state = it.optString("state", "bot"),
                agentName = it.optStringOrNull("agentName"),
                agentAvatarUrl = it.optStringOrNull("agentAvatarUrl"),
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

/** Every colour a chat screen draws in one mode, from the server, already checked for readable contrast. */
data class ChatColors(
    val background: String, val header: String, val onHeader: String, val accent: String, val onAccent: String, val mine: String,
    val onMine: String, val theirs: String, val onTheirs: String, val muted: String, val tick: String, val link: String,
) {
    fun toJson(): JSONObject = JSONObject().apply { KEYS.zip(values()).forEach { (k, v) -> put(k, v) } }
    private fun values() = listOf(background, header, onHeader, accent, onAccent, mine, onMine, theirs, onTheirs, muted, tick, link)

    companion object {
        private val KEYS = listOf("background", "header", "onHeader", "accent", "onAccent", "mine", "onMine", "theirs", "onTheirs", "muted", "tick", "link")
        private val HEX = Regex("^#[0-9a-fA-F]{6}$")

        /** Null unless every colour is present and well formed, so a screen falls back to its own palette. */
        fun from(o: JSONObject?): ChatColors? {
            val v = KEYS.map { k -> o?.optStringOrNull(k)?.takeIf { HEX.matches(it) } ?: return null }
            return ChatColors(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11])
        }
    }
}

data class ChatTheme(
    val accent: String? = null,
    val teamName: String? = null,
    val avatarUrl: String? = null,
    val greeting: String = "Hi! How can we help?",
    /** The preset palette chosen in the console, or null for one made from the accent. */
    val palette: String? = null,
    /** The server's colours for light and dark mode; null from older servers. */
    val light: ChatColors? = null,
    val dark: ChatColors? = null,
) {
    fun toJson(): JSONObject = JSONObject().put("greeting", greeting).apply {
        accent?.let { put("accent", it) }
        teamName?.let { put("teamName", it) }
        avatarUrl?.let { put("avatarUrl", it) }
        palette?.let { put("palette", it) }
        if (light != null && dark != null) put("colors", JSONObject().put("light", light.toJson()).put("dark", dark.toJson()))
    }

    companion object {
        fun from(o: JSONObject?): ChatTheme {
            val colors = o?.optJSONObject("colors")
            val light = ChatColors.from(colors?.optJSONObject("light"))
            val dark = ChatColors.from(colors?.optJSONObject("dark"))
            return ChatTheme(
                o?.optStringOrNull("accent"), o?.optStringOrNull("teamName"), o?.optStringOrNull("avatarUrl"),
                o?.optStringOrNull("greeting") ?: "Hi! How can we help?", o?.optStringOrNull("palette"),
                light.takeIf { dark != null }, dark.takeIf { light != null },
            )
        }
    }
}

data class ChatPoint(val x: Double, val y: Double, val at: Long)

/** The area the team marked on the shared screen, as fractions of its size. */
data class ChatHighlight(val x: Double, val y: Double, val w: Double, val h: Double)

/** Everything a chat screen draws. `status`: loading, ready, paused (trial over, unpaid), off, or offline. */
/** A notice about how the customer writes: a warning for foul language, or the strict warning once it keeps happening. */
data class ChatConduct(
    /** `warning` or `strict`. */
    val level: String,
    val strikes: Int,
    val text: String,
) {
    val strict: Boolean get() = level == "strict"

    companion object {
        fun from(json: org.json.JSONObject?): ChatConduct? {
            json ?: return null
            val text = json.optString("text").takeIf { it.isNotEmpty() } ?: return null
            return ChatConduct(if (json.optString("level") == "strict") "strict" else "warning", json.optInt("strikes"), text)
        }
    }
}

/** How far the picture, voice note or file being sent has got. */
data class ChatUpload(val clientId: String, val percent: Int)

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
    val upload: ChatUpload? = null,
    val error: String? = null,
    /** Screen sharing: `asked` (the team asked to see this app's screen) or `on` (sharing). */
    val screen: String? = null,
    /** Who asked to see the screen. */
    val screenAskedBy: String? = null,
    /** Where the team last pointed on the shared screen, as fractions of its width and height. */
    val point: ChatPoint? = null,
    /** The customer's chat notification switch: when off, replies do not push to this phone. */
    val notify: Boolean = true,
    /** Set when the last message used foul language; show it to the customer, then clear it with `dismissConduct()`. */
    val conduct: ChatConduct? = null,
    val highlight: ChatHighlight? = null,
    /** The latest picture of the team member's own screen, as a data URL. */
    val agentFrame: String? = null,
    val agentSharing: Boolean = false,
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
