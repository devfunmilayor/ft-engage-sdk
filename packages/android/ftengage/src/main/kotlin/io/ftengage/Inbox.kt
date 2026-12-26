package io.ftengage

import org.json.JSONObject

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
                InboxMessage(
                    id, title, r.text("body") ?: "", r.text("imageUrl"), r.text("deepLink"), r.text("createdAt"), r.optBoolean("read", false),
                    InAppFont.parse(style?.opt("title")), InAppFont.parse(style?.opt("body")),
                )
            })
        }
    }
}

/** The deep link set on the campaign a notification came from, or null. */
fun pushLink(data: Map<String, String?>): String? = data["deepLink"]?.takeIf { it.isNotEmpty() && it.length <= 500 }
