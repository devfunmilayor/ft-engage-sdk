package io.ftengage

import org.json.JSONArray
import org.json.JSONObject

/** One line in a support chat. `author` is customer, bot (the AI agent), agent (a person) or system. */
data class SupportChatMessage(val id: String, val author: String, val body: String, val at: String) {
    val mine: Boolean get() = author == "customer"
}

/** A ringing or active voice call on the chat. */
data class SupportCallInfo(val id: String, val status: String, val startedBy: String)

/** The customer's chat with the app's team. `status` is none before the first message. */
data class SupportChat(val id: String?, val status: String, val messages: List<SupportChatMessage>, val call: SupportCallInfo? = null) {
    val withPerson: Boolean get() = status == "assigned"
    val waitingForPerson: Boolean get() = status == "queued"

    companion object {
        private val AUTHORS = setOf("customer", "bot", "agent", "system")

        internal fun messages(raw: JSONArray?): List<SupportChatMessage> = (0 until (raw?.length() ?: 0)).mapNotNull { i ->
            val m = raw!!.optJSONObject(i) ?: return@mapNotNull null
            val author = m.optString("author")
            if (m.optString("id").isEmpty() || author !in AUTHORS || m.optString("at").isEmpty()) null
            else SupportChatMessage(m.getString("id"), author, m.optString("body"), m.getString("at"))
        }

        internal fun call(raw: JSONObject?): SupportCallInfo? =
            raw?.takeIf { it.optString("id").isNotEmpty() }?.let { SupportCallInfo(it.getString("id"), it.optString("status"), it.optString("startedBy")) }

        /** Reads GET or POST /v1/support/chat, adding new lines after the ones already shown. */
        fun parse(body: String, before: List<SupportChatMessage> = emptyList()): SupportChat? {
            val json = runCatching { JSONObject(body) }.getOrNull() ?: return null
            val c = json.optJSONObject("conversation")
            val seen = before.map { it.id }.toSet()
            return SupportChat(c?.optString("id")?.takeIf { it.isNotEmpty() }, c?.optString("status")?.takeIf { it.isNotEmpty() } ?: "none", before + messages(json.optJSONArray("messages")).filter { it.id !in seen })
        }

        /** Reads a `myChat` push from the live socket. */
        fun live(raw: JSONObject?): SupportChat? = raw?.let {
            SupportChat(it.optString("id").takeIf { id -> id.isNotEmpty() }, it.optString("status", "none"), messages(it.optJSONArray("messages")), call(it.optJSONObject("call")))
        }
    }
}

/** What happened when the customer asked for a person. */
enum class Handoff { CONNECTING, TEAM_UNAVAILABLE, FAILED }

private fun FtEngage.supportHeaders(): Map<String, String> {
    val h = mutableMapOf("content-type" to "application/json", "authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
    config.appId?.let { h["x-engage-app"] = it }
    return h
}

private fun FtEngage.supportUrl(path: String) = config.endpoint.trimEnd('/') + path

/** The customer's support chat so far, or null when it cannot be read. Call it off the main thread. */
fun FtEngage.supportChat(): SupportChat? {
    val (status, body) = runCatching { transport.get(supportUrl("/v1/support/chat?installId=$installId"), supportHeaders()) }.getOrNull() ?: return null
    return if (status == 200) SupportChat.parse(body) else null
}

/** Sends a message to the app's team; the AI agent's answer comes back with it. Call it off the main thread. */
fun FtEngage.sendSupportMessage(body: String, name: String? = null, email: String? = null, current: SupportChat? = null): SupportChat? {
    val text = body.trim()
    if (text.isEmpty() || text.length > 4000) return null
    val payload = JSONObject().put("installId", installId).put("body", text)
    name?.let { payload.put("name", it) }
    email?.let { payload.put("email", it) }
    val (status, reply) = runCatching { transport.exchange(supportUrl("/v1/support/chat"), supportHeaders(), payload.toString()) }.getOrNull() ?: return null
    return if (status == 200) SupportChat.parse(reply, current?.messages ?: emptyList()) else null
}

/** "Talk to a person": hands the chat from the AI agent to the team. Call it off the main thread. */
fun FtEngage.talkToPerson(): Handoff {
    val status = runCatching { transport.post(supportUrl("/v1/support/chat/handoff"), supportHeaders(), JSONObject().put("installId", installId).toString()) }.getOrNull()
    return when (status) {
        200 -> Handoff.CONNECTING
        402 -> Handoff.TEAM_UNAVAILABLE
        else -> Handoff.FAILED
    }
}

/**
 * Pushes the chat to [onChange] while the chat screen is open; call the returned function to close the socket.
 * Needs `liveEndpoint` and OkHttp in your app; without them it does nothing.
 */
fun FtEngage.watchSupportChat(onChange: (SupportChat?) -> Unit): () -> Unit {
    val live = config.liveEndpoint ?: return {}
    return runCatching { LiveChatSocket.open(live, config.publicKey, installId, onChange, seal = config.seal, deviceSecret = deviceSecret) }.getOrElse { {} }
}

/** A call placed to the team: its id, the ICE servers as JSON, and whether the team was already ringing this chat. */
data class PlacedCall(val callId: String, val iceServers: String, val merged: Boolean)

/**
 * Places a call to the team on the customer's chat. [PlacedCall.merged] is true when the team was already ringing, so
 * pressing call picked that call up: answer it with [answerSupportCall] instead of waiting for an offer. Null when no
 * call could start, for example no agent on the chat yet or a call already under way.
 */
fun FtEngage.placeSupportCall(): PlacedCall? {
    val (status, body) = runCatching { transport.exchange(supportUrl("/v1/support/chat/call"), supportHeaders(), JSONObject().put("installId", installId).toString()) }.getOrNull() ?: return null
    if (status != 201 && status != 200) return null
    val json = runCatching { JSONObject(body) }.getOrNull() ?: return null
    val id = json.optJSONObject("call")?.optString("id")?.takeIf { it.isNotEmpty() } ?: return null
    return PlacedCall(id, json.optJSONArray("iceServers")?.toString() ?: "[]", json.optBoolean("merged", false))
}

/**
 * Starts a voice call with the team on the customer's chat: (call id, ICE servers as JSON), or null when there is no
 * agent yet. Also null when the team was already calling and this press picked their call up; use [placeSupportCall].
 */
fun FtEngage.startSupportCall(): Pair<String, String>? {
    val placed = placeSupportCall() ?: return null
    return if (placed.merged) null else placed.callId to placed.iceServers
}

/**
 * Answers the agent's ringing call; returns the ICE servers as JSON, or null. The team sets up the recording before a
 * call can be answered, so a call answered in the first moments is retried briefly.
 */
fun FtEngage.answerSupportCall(callId: String): String? {
    repeat(8) {
        val (status, body) = runCatching { transport.exchange(supportUrl("/v1/support/chat/call/$callId/answer"), supportHeaders(), JSONObject().put("installId", installId).toString()) }.getOrNull() ?: return null
        if (status == 200) return runCatching { JSONObject(body).optJSONArray("iceServers")?.toString() ?: "[]" }.getOrNull()
        if (status != 409 || !body.contains("recording_required")) return null
        Thread.sleep(500)
    }
    return null
}

/** Ends a call, so its minutes are counted. */
fun FtEngage.endSupportCall(callId: String) {
    runCatching { transport.post(supportUrl("/v1/support/chat/call/$callId/end"), supportHeaders(), JSONObject().put("installId", installId).toString()) }
}
