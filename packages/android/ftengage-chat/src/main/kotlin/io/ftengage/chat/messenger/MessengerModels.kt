package io.ftengage.chat.messenger

import io.ftengage.InboxMessage
import io.ftengage.chat.ChatTheme
import io.ftengage.chat.optIntOrNull
import io.ftengage.chat.optStringOrNull
import org.json.JSONArray
import org.json.JSONObject

enum class MessengerTab(val key: String, val label: String) { CHATS("chats", "Chats"), CALLS("calls", "Calls"), UPDATES("updates", "Updates"), HELP("help", "Help") }

enum class CallFilter(val key: String, val label: String) { ALL("all", "All"), MISSED("missed", "Missed"), RECEIVED("received", "Received"), DIALLED("dialled", "Dialled") }

data class Walkthrough(val on: Boolean = false, val version: Int = 1, val done: Boolean = false, val text: Map<String, String> = emptyMap())

/** A topic the project offers before a new chat. */
data class ChatTopicChoice(val id: String, val title: String, val hint: String = "")

/** What the company has switched on. A part that is off is absent, never greyed out. */
data class MessengerFeatures(
    val chats: Boolean = true,
    val calls: Boolean = false,
    val customerCalls: Boolean = false,
    val history: Boolean = false,
    val inbox: Boolean = false,
    val help: Boolean = false,
    val attachments: Boolean = true,
    val voiceNotes: Boolean = true,
    val screenShare: Boolean = false,
    val assistant: Boolean = false,
    val walkthrough: Walkthrough = Walkthrough(),
    val order: List<MessengerTab> = listOf(MessengerTab.CHATS),
    val first: MessengerTab? = null,
    val replyTime: String? = null,
    val tickets: Boolean = false,
    val reactions: Boolean = false,
    val topics: List<ChatTopicChoice> = emptyList(),
    /** One chat can be silenced on this phone. */
    val mute: Boolean = false,
    val mutedChats: Set<String> = emptySet(),
    /** The signed in customer can have a chat emailed to them. */
    val emailCopy: Boolean = false,
) {
    internal companion object {
        fun from(o: JSONObject): MessengerFeatures {
            val d = MessengerFeatures()
            val w = o.optJSONObject("walkthrough")
            val tabs = o.optJSONObject("tabs")
            fun tab(key: String?) = MessengerTab.entries.firstOrNull { it.key == key }
            val order = tabs?.optJSONArray("order")?.let { a -> List(a.length()) { a.optString(it) }.mapNotNull(::tab) }
            return MessengerFeatures(
                o.optBoolean("chats", d.chats), o.optBoolean("calls"), o.optBoolean("customerCalls"), o.optBoolean("history"),
                o.optBoolean("inbox"), o.optBoolean("help"), o.optBoolean("attachments", true), o.optBoolean("voiceNotes", true),
                o.optBoolean("screenShare"), o.optBoolean("assistant"),
                Walkthrough(
                    w?.optBoolean("on") ?: false, w?.optInt("version", 1) ?: 1, w?.optBoolean("done") ?: false,
                    w?.optJSONObject("text")?.let { t -> t.keys().asSequence().mapNotNull { k -> t.optStringOrNull(k)?.let { k to it } }.toMap() } ?: emptyMap(),
                ),
                order ?: d.order, tab(tabs?.optStringOrNull("first")), o.optStringOrNull("replyTime"),
                o.optBoolean("tickets"), o.optBoolean("reactions"),
                o.optJSONArray("topics")?.let { a ->
                    (0 until a.length()).mapNotNull { a.optJSONObject(it) }.mapNotNull { t ->
                        val id = t.optStringOrNull("id")
                        val title = t.optStringOrNull("title")
                        if (id == null || title == null) null else ChatTopicChoice(id, title, t.optStringOrNull("hint").orEmpty())
                    }
                }.orEmpty(),
                o.optBoolean("mute"),
                o.optJSONArray("mutedChats")?.let { a -> (0 until a.length()).map { a.optString(it) }.toSet() }.orEmpty(),
                o.optBoolean("emailCopy"),
            )
        }
    }
}

data class Badges(val chats: Int? = null, val missedCalls: Int? = null, val inbox: Int? = null) {
    val total get() = (chats ?: 0) + (missedCalls ?: 0) + (inbox ?: 0)
}

data class HistoryItem(
    val id: String,
    val title: String?,
    val state: String,
    val agentName: String?,
    val agentAvatarUrl: String?,
    val agentOnline: Boolean?,
    val preview: String?,
    val unread: Int,
    val lastMessageAt: String,
    val thisDevice: Boolean = true,
) {
    val ended get() = state == "ended"

    internal companion object {
        fun from(o: JSONObject): HistoryItem {
            val last = o.optJSONObject("lastMessage")
            return HistoryItem(
                o.optString("id"), o.optStringOrNull("title"), o.optString("state"), o.optStringOrNull("agentName"), o.optStringOrNull("agentAvatarUrl"),
                if (o.has("agentOnline") && !o.isNull("agentOnline")) o.optBoolean("agentOnline") else null,
                last?.let { if (it.optBoolean("deleted")) "Deleted message" else it.optString("preview") },
                o.optInt("unread"), o.optString("lastMessageAt"), o.optBoolean("thisDevice", true),
            )
        }
    }
}

data class CallItem(
    val id: String,
    val conversationId: String,
    val chatTitle: String?,
    /** `missed`, `dialled` or `received`, from the customer's side. */
    val direction: String,
    val reason: String?,
    val startedAt: String,
    val seconds: Int?,
    val agentName: String?,
) {
    internal companion object {
        fun from(o: JSONObject) = CallItem(
            o.optString("id"), o.optString("conversationId"), o.optStringOrNull("chatTitle"), o.optString("direction"), o.optStringOrNull("reason"),
            o.optString("startedAt"), o.optIntOrNull("seconds"), o.optStringOrNull("agentName"),
        )
    }
}

data class TicketStep(val at: String, val status: String, val note: String?)

/** A ticket the team raised on one of this person's chats. The timeline comes only with a single ticket. */
data class TicketItem(
    val id: String,
    val number: Int,
    val subject: String,
    /** `open`, `pending`, `resolved` or `closed`. */
    val status: String,
    val conversationId: String?,
    val createdAt: String,
    val updatedAt: String,
    val dueAt: String?,
    val timeline: List<TicketStep> = emptyList(),
) {
    val done get() = status == "resolved" || status == "closed"

    internal companion object {
        fun from(o: JSONObject) = TicketItem(
            o.optString("id"), o.optInt("number"), o.optString("subject"), o.optString("status", "open"), o.optStringOrNull("conversationId"),
            o.optString("createdAt"), o.optString("updatedAt"), o.optStringOrNull("dueAt"),
            o.optJSONArray("timeline").objects().map { TicketStep(it.optString("at"), it.optString("status"), it.optStringOrNull("note")) },
        )
    }
}

data class ActiveCall(val id: String, val conversationId: String, val status: String, val startedBy: String, val agentName: String?) {
    val ringingUs get() = status == "ringing" && startedBy == "agent"

    internal companion object {
        fun from(o: JSONObject?) = o?.let { ActiveCall(it.optString("id"), it.optString("conversationId"), it.optString("status"), it.optString("startedBy"), it.optStringOrNull("agentName")) }
    }
}

data class HelpArticle(val id: String, val title: String, val topic: String = "", val summary: String = "", val steps: List<String> = emptyList(), val body: List<String> = emptyList())

/** Your help content. The messenger shows a Help tab only when one is given and the company has Help on. */
interface EngageHelpSource {
    suspend fun search(query: String): List<HelpArticle>
    suspend fun helpful(articleId: String, yes: Boolean) {}

    /** The whole article, when a search only lists titles and summaries. */
    suspend fun article(articleId: String): HelpArticle? = null
}

/** A subject offered when starting a new chat. */
data class EngageTopic(val title: String, val subtitle: String? = null)

data class MessengerSnapshot(
    /** loading, ready, offline, paused or signin. */
    val status: String = "loading",
    val theme: ChatTheme? = null,
    val features: MessengerFeatures = MessengerFeatures(),
    val badges: Badges = Badges(),
    val teamOnline: Boolean? = null,
    val call: ActiveCall? = null,
    val history: List<HistoryItem>? = null,
    val historyCursor: String? = null,
    val query: String = "",
    val calls: List<CallItem>? = null,
    val callsCursor: String? = null,
    val filter: CallFilter = CallFilter.ALL,
    val inbox: List<InboxMessage>? = null,
    val inboxSignIn: Boolean = false,
    /** Chats pinned on this device. */
    val pins: Set<String> = emptySet(),
    /** Null until asked for: not known is not the same as none. */
    val tickets: List<TicketItem>? = null,
    val ticketsCursor: String? = null,
    val ticketsFailed: Boolean = false,
    /** Goes up each time the server says tickets changed, so an open ticket is read again. */
    val ticketsChanged: Int = 0,
)

fun visibleTabs(f: MessengerFeatures, help: Boolean): List<MessengerTab> {
    val shown = f.order.filter {
        when (it) {
            MessengerTab.CHATS -> f.chats
            MessengerTab.CALLS -> f.calls && f.history
            MessengerTab.UPDATES -> f.inbox
            MessengerTab.HELP -> f.help && help
        }
    }
    return shown.ifEmpty { listOf(MessengerTab.CHATS) }
}

internal fun JSONArray?.objects(): List<JSONObject> = this?.let { a -> List(a.length()) { a.getJSONObject(it) } } ?: emptyList()
