package io.ftengage

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject

/** graphql-ws over an OkHttp WebSocket, subscribed to this device's chat only. */
internal object LiveChatSocket {
    const val QUERY = "subscription { myChat { id status messages { id author body at } call { id status startedBy } } }"

    fun handle(text: String, send: (String) -> Unit, onChange: (SupportChat?) -> Unit) {
        val m = runCatching { JSONObject(text) }.getOrNull() ?: return
        when (m.optString("type")) {
            "connection_ack" -> send(JSONObject().put("id", "1").put("type", "subscribe").put("payload", JSONObject().put("query", QUERY)).toString())
            "ping" -> send(JSONObject().put("type", "pong").toString())
            "next" -> onChange(SupportChat.live(m.optJSONObject("payload")?.optJSONObject("data")?.optJSONObject("myChat")))
        }
    }

    fun init(publicKey: String, installId: String, deviceSecret: String? = null): String =
        JSONObject().put("type", "connection_init").put("payload", JSONObject().put("authorization", "Bearer $publicKey").put("installId", installId).apply { deviceSecret?.let { put("deviceSecret", it) } }).toString()

    /**
     * Opens the socket and calls [onChange] with each pushed state until the returned function is called. If the socket
     * drops it is opened again after a growing wait, so a call from the team still reaches the device after a network
     * change. [retryBaseMs] is the first wait.
     */
    fun open(url: String, publicKey: String, installId: String, onChange: (SupportChat?) -> Unit, retryBaseMs: Long = 1000, seal: SealPolicy = SealPolicy(), deviceSecret: String? = null): () -> Unit {
        val request = Request.Builder().url(url).header("Sec-WebSocket-Protocol", "graphql-transport-ws").build()
        val lock = Any()
        var stopped = false
        var failures = 0
        var current: WebSocket? = null
        var connect: () -> Unit = {}
        fun lost(ws: WebSocket) {
            val wait = synchronized(lock) {
                if (stopped || current !== ws) return
                failures += 1
                retryBaseMs shl minOf(failures - 1, 5)
            }
            Thread { Thread.sleep(wait); connect() }.start()
        }
        connect = {
            synchronized(lock) {
                if (!stopped) {
                    current = sealedWebSocket(OkHttpClient(), request, object : WebSocketListener() {
                        override fun onOpen(webSocket: WebSocket, response: Response) { webSocket.send(init(publicKey, installId, deviceSecret)) }
                        override fun onMessage(webSocket: WebSocket, text: String) {
                            synchronized(lock) { failures = 0 }
                            handle(text, { webSocket.send(it) }, onChange)
                        }
                        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) { lost(webSocket) }
                        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) { lost(webSocket) }
                    }, seal)
                }
            }
        }
        connect()
        return {
            synchronized(lock) {
                stopped = true
                current?.close(1000, null)
            }
        }
    }
}
