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

    fun init(publicKey: String, installId: String): String =
        JSONObject().put("type", "connection_init").put("payload", JSONObject().put("authorization", "Bearer $publicKey").put("installId", installId)).toString()

    fun open(url: String, publicKey: String, installId: String, onChange: (SupportChat?) -> Unit): () -> Unit {
        val request = Request.Builder().url(url).header("Sec-WebSocket-Protocol", "graphql-transport-ws").build()
        val socket = sealedWebSocket(OkHttpClient(), request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) { webSocket.send(init(publicKey, installId)) }
            override fun onMessage(webSocket: WebSocket, text: String) { handle(text, { webSocket.send(it) }, onChange) }
        })
        return { socket.close(1000, null) }
    }
}
