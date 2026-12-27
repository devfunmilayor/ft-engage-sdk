package io.ftengage

import org.json.JSONObject

/** A button on an inbox card. */
data class InboxButton(val label: String, val link: String?)

/** One message in the App Inbox. */
data class InboxMessage(
    val id: String,
    val title: String,
    val body: String,
    val imageUrl: String?,
    val deepLink: String?,
    val createdAt: String?,
    val read: Boolean,
    /** How the campaign asked for the title and text to be set, when it did. Use them in your inbox screen. */
    val titleFont: InAppFont? = null,
    val bodyFont: InAppFont? = null,
    /** Up to two, each with where it goes. */
    val buttons: List<InboxButton> = emptyList(),
    val category: String? = null,
    /** Kept at the top of the inbox. The messages already come in that order. */
    val pinned: Boolean = false,
    /** Set when the campaign chose how long the message stays. */
    val expiresAt: String? = null,
)

/** The App Inbox: messages from inbox campaigns, newest first. */
data class Inbox(val messages: List<InboxMessage>) {
    val unread: Int get() = messages.count { !it.read }

    companion object {
        /** Reads the server's answer, keeping only well-formed messages, or null when it is not JSON. */
        fun parse(json: String): Inbox? {
            val root = runCatching { JSONObject(json) }.getOrNull() ?: return null
            val rows = root.optJSONArray("messages") ?: return Inbox(emptyList())
            fun JSONObject.text(key: String): String? = optString(key, "").takeIf { has(key) && !isNull(key) && it.isNotEmpty() }
            return Inbox((0 until rows.length()).mapNotNull { i ->
                val r = rows.optJSONObject(i) ?: return@mapNotNull null
                val id = r.text("id") ?: return@mapNotNull null
                val title = r.text("title") ?: return@mapNotNull null
                val style = r.optJSONObject("style")
                val listed = r.optJSONArray("buttons")
                val buttons = (0 until (listed?.length() ?: 0)).mapNotNull { n ->
                    val b = listed?.optJSONObject(n) ?: return@mapNotNull null
                    b.text("label")?.let { InboxButton(it, b.text("link")) }
                }.take(2)
                InboxMessage(
                    id, title, r.text("body") ?: "", r.text("imageUrl"), r.text("deepLink"), r.text("createdAt"), r.optBoolean("read", false),
                    InAppFont.parse(style?.opt("title")), InAppFont.parse(style?.opt("body")),
                    buttons, r.text("category"), r.optBoolean("pinned", false), r.text("expiresAt"),
                )
            })
        }
    }
}

/** The deep link set on the campaign a notification came from, or null. */
fun pushLink(data: Map<String, String?>): String? = data["deepLink"]?.takeIf { it.isNotEmpty() && it.length <= 500 }
