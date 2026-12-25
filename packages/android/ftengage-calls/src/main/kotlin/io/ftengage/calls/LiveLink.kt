package io.ftengage.calls

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject

/** A minimal graphql-ws client for one device: subscriptions and mutations on one OkHttp socket. */
class LiveLink @JvmOverloads constructor(private val url: String, private val publicKey: String, private val installId: String, private val seal: io.ftengage.SealPolicy = io.ftengage.SealPolicy(), private val deviceSecret: String? = null) {
    private var socket: WebSocket? = null
    private var ready = false
    private val queued = mutableListOf<String>()
    private var next = 0
    private val handlers = mutableMapOf<String, Pair<(JSONObject) -> Unit, Boolean>>()

    @Synchronized private fun raw(text: String, always: Boolean = false) {
        if (ready || always) socket?.send(text) else queued += text
    }

    @Synchronized private fun open() {
        if (socket != null) return
        val request = Request.Builder().url(url).header("Sec-WebSocket-Protocol", "graphql-transport-ws").build()
        socket = io.ftengage.sealedWebSocket(OkHttpClient(), request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                webSocket.send(JSONObject().put("type", "connection_init").put("payload", JSONObject().put("authorization", "Bearer $publicKey").put("installId", installId).apply { deviceSecret?.let { put("deviceSecret", it) } }).toString())
            }
            override fun onMessage(webSocket: WebSocket, text: String) { onText(text) }
        }, seal)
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

    private fun start(query: String, variables: JSONObject, once: Boolean, onData: (JSONObject) -> Unit): String {
        val id = synchronized(this) { (++next).toString().also { handlers[it] = onData to once } }
        open()
        raw(JSONObject().put("id", id).put("type", "subscribe").put("payload", JSONObject().put("query", query).put("variables", variables)).toString())
        return id
    }

    /** Runs a subscription; call the returned function to stop it. */
    fun subscribe(query: String, variables: JSONObject, onData: (JSONObject) -> Unit): () -> Unit {
        val id = start(query, variables, false, onData)
        return {
            raw(JSONObject().put("id", id).put("type", "complete").toString())
            done(id)
        }
    }

    /** Runs a mutation and ignores its answer. */
    fun send(query: String, variables: JSONObject) { start(query, variables, true) {} }
}
