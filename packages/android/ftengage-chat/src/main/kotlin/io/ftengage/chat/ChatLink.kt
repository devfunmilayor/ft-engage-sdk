package io.ftengage.chat

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject

/** graphql-ws for one chat session: signs in with the session token (never a key), reports a dropped socket. */
internal class ChatLink(private val url: String, private val seal: io.ftengage.SealPolicy = io.ftengage.SealPolicy(), private val token: () -> String) {
    private var socket: WebSocket? = null
    private var ready = false
    private val queued = mutableListOf<String>()
    private var next = 0
    private val handlers = mutableMapOf<String, Triple<(JSONObject) -> Unit, Boolean, (() -> Unit)?>>()

    @Synchronized private fun raw(text: String, always: Boolean = false) {
        if (ready || always) socket?.send(text) else queued += text
    }

    @Synchronized private fun open() {
        if (socket != null) return
        val request = Request.Builder().url(url).header("Sec-WebSocket-Protocol", "graphql-transport-ws").build()
        socket = io.ftengage.sealedWebSocket(OkHttpClient(), request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                webSocket.send(JSONObject().put("type", "connection_init").put("payload", JSONObject().put("chatToken", token())).toString())
            }
            override fun onMessage(webSocket: WebSocket, text: String) = onText(text)
            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = dropped()
            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) = dropped()
        }, seal)
    }

    private fun dropped() {
        val ends = synchronized(this) {
            val e = handlers.values.mapNotNull { it.third }
            handlers.clear()
            queued.clear()
            ready = false
            socket = null
            e
        }
        ends.forEach { it() }
    }

    private fun onText(text: String) {
        val m = runCatching { JSONObject(text) }.getOrNull() ?: return
        when (m.optString("type")) {
            "connection_ack" -> synchronized(this) {
                ready = true
                queued.forEach { socket?.send(it) }
                queued.clear()
            }
            "ping" -> raw(JSONObject().put("type", "pong").toString(), always = true)
            "next" -> {
                val id = m.optString("id")
                val h = synchronized(this) { handlers[id] }
                m.optJSONObject("payload")?.optJSONObject("data")?.let { h?.first?.invoke(it) }
                if (h?.second == true) done(id)
            }
        }
    }

    @Synchronized private fun done(id: String) {
        handlers.remove(id)
        if (handlers.isEmpty()) {
            socket?.close(1000, null)
            socket = null
            ready = false
        }
    }

    private fun start(query: String, variables: JSONObject, once: Boolean, onEnd: (() -> Unit)?, onData: (JSONObject) -> Unit): String {
        val id = synchronized(this) { (++next).toString().also { handlers[it] = Triple(onData, once, onEnd) } }
        open()
        raw(JSONObject().put("id", id).put("type", "subscribe").put("payload", JSONObject().put("query", query).put("variables", variables)).toString())
        return id
    }

    fun subscribe(query: String, variables: JSONObject, onEnd: () -> Unit, onData: (JSONObject) -> Unit): () -> Unit {
        val id = start(query, variables, false, onEnd, onData)
        return {
            synchronized(this) { handlers[id] = handlers[id]?.copy(third = null) ?: return@synchronized }
            raw(JSONObject().put("id", id).put("type", "complete").toString())
            done(id)
        }
    }

    fun send(query: String, variables: JSONObject) { start(query, variables, true, null) {} }
}
