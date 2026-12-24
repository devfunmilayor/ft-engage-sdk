package io.ftengage

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap

private val liveKeys = ConcurrentHashMap<String, EnvelopeKey>()

/**
 * The server's public key for this socket's host, or null when it has none. A failure throws; it is never sent plain.
 * With a [policy] that requires sealing, no key or an unpinned key is a failure too.
 */
internal fun liveKey(socketUrl: String, policy: SealPolicy = SealPolicy()): EnvelopeKey? {
    val key = fetchLiveKey(socketUrl)
    if (key == null) {
        if (policy.required) throw java.io.IOException("envelope_required")
        return null
    }
    policy.checkKey(key.publicKey)
    return key
}

private fun fetchLiveKey(socketUrl: String): EnvelopeKey? {
    val origin = socketUrl.replaceFirst("wss:", "https:").replaceFirst("ws:", "http:").substringBefore("/v1/graphql/ws").trimEnd('/')
    val url = "$origin/v1/envelope/key"
    liveKeys[url]?.let { return it }
    val c = URL(url).openConnection() as HttpURLConnection
    try {
        c.connectTimeout = 15_000
        c.readTimeout = 15_000
        if (c.responseCode == 404) return null
        if (c.responseCode != 200) throw java.io.IOException("envelope_key_unavailable")
        val j = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
        return EnvelopeKey(j.getString("kid"), fromBase64(j.getString("publicKey"))).also { liveKeys[url] = it }
    } finally {
        c.disconnect()
    }
}

/**
 * Opens a websocket that, when the server has a key, says hello first and seals every frame both ways. The listener
 * sees an ordinary socket: `onOpen` fires once the connection is ready, and messages arrive already opened.
 */
@JvmOverloads
fun sealedWebSocket(client: OkHttpClient, request: Request, listener: WebSocketListener, policy: SealPolicy = SealPolicy()): WebSocket = SealedSocket(client, request, listener, policy)

private class SealedSocket(client: OkHttpClient, request: Request, private val listener: WebSocketListener, policy: SealPolicy) : WebSocket {
    @Volatile private var stream: EnvelopeStream? = null
    @Volatile private var ready = false
    private var opened: Response? = null
    private val queued = ArrayList<String>()
    private val socket: WebSocket = client.newWebSocket(request, object : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) {
            opened = response
            Thread {
                try {
                    val key = liveKey(request.url.toString(), policy)
                    if (key == null) {
                        becomeReady()
                    } else {
                        val s = EnvelopeStream(key)
                        stream = s
                        webSocket.send(s.hello)
                    }
                } catch (e: Exception) {
                    webSocket.close(1011, "envelope_key_unavailable")
                }
            }.start()
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            val s = stream
            // Until the key is known nothing is delivered: a sealing server sends nothing before the hello.
            if (s == null) {
                if (ready) listener.onMessage(this@SealedSocket, text)
                return
            }
            if (!ready) return becomeReady()
            try {
                listener.onMessage(this@SealedSocket, s.open(text))
            } catch (e: Exception) {
                webSocket.close(1002, "bad_frame")
            }
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) = listener.onClosing(this@SealedSocket, code, reason)
        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) = listener.onClosed(this@SealedSocket, code, reason)
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = listener.onFailure(this@SealedSocket, t, response)
    })

    private fun becomeReady() {
        val pending = synchronized(queued) {
            ready = true
            queued.toList().also { queued.clear() }
        }
        opened?.let { listener.onOpen(this, it) }
        pending.forEach { send(it) }
    }

    override fun request() = socket.request()
    override fun queueSize() = socket.queueSize()
    override fun send(text: String): Boolean {
        synchronized(queued) {
            if (!ready) {
                queued += text
                return true
            }
        }
        return socket.send(stream?.seal(text) ?: text)
    }

    override fun send(bytes: ByteString) = socket.send(bytes)
    override fun close(code: Int, reason: String?) = socket.close(code, reason)
    override fun cancel() = socket.cancel()
}
