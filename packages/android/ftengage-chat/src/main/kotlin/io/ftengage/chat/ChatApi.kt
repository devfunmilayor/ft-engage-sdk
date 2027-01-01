package io.ftengage.chat

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okio.BufferedSink
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

/** How chat talks to the network; replace it in tests. */
interface ChatHttp {
    suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String>
    suspend fun put(url: String, headers: Map<String, String>, body: ByteArray): Int

    /** Like [put], telling how many bytes have gone. Called from any thread. */
    suspend fun putReporting(url: String, headers: Map<String, String>, body: ByteArray, onSent: (Int) -> Unit): Int = put(url, headers, body)
}

class OkHttpChatHttp(private val client: OkHttpClient = OkHttpClient.Builder().callTimeout(30, TimeUnit.SECONDS).build()) : ChatHttp {
    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> = withContext(Dispatchers.IO) {
        val b = Request.Builder().url(url)
        headers.forEach { (k, v) -> b.header(k, v) }
        b.method(method, body?.toRequestBody("application/json".toMediaType()))
        client.newCall(b.build()).execute().use { it.code to (it.body?.string() ?: "") }
    }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray): Int = upload(url, headers, body.toRequestBody(headers["content-type"]?.toMediaType()))

    override suspend fun putReporting(url: String, headers: Map<String, String>, body: ByteArray, onSent: (Int) -> Unit): Int =
        upload(url, headers, object : RequestBody() {
            override fun contentType() = headers["content-type"]?.toMediaType()
            override fun contentLength() = body.size.toLong()
            override fun writeTo(sink: BufferedSink) {
                var at = 0
                while (at < body.size) {
                    val n = minOf(16_384, body.size - at)
                    sink.write(body, at, n)
                    sink.flush()
                    at += n
                    onSent(at)
                }
            }
        })

    private suspend fun upload(url: String, headers: Map<String, String>, body: RequestBody): Int = withContext(Dispatchers.IO) {
        val b = Request.Builder().url(url).put(body)
        headers.forEach { (k, v) -> b.header(k, v) }
        client.newBuilder().callTimeout(2, TimeUnit.MINUTES).build().newCall(b.build()).execute().use { it.code }
    }
}

/** Seals chat calls to the API; media uploads to storage links stay as they are. */
class SealedChatHttp @JvmOverloads constructor(private val plain: ChatHttp, endpoint: String, seal: io.ftengage.SealPolicy = io.ftengage.SealPolicy()) : ChatHttp {
    private val sealed = io.ftengage.SealedTransport(io.ftengage.HttpTransport(), endpoint, policy = seal)

    override suspend fun send(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> =
        if (method == "GET" || method == "POST" || withContext(Dispatchers.IO) { sealed.canSeal(url) }) {
            withContext(Dispatchers.IO) { sealed.sealed(method, url, headers, body) }
        } else {
            plain.send(method, url, headers, body)
        }

    override suspend fun put(url: String, headers: Map<String, String>, body: ByteArray): Int = plain.put(url, headers, body)

    override suspend fun putReporting(url: String, headers: Map<String, String>, body: ByteArray, onSent: (Int) -> Unit): Int = plain.putReporting(url, headers, body, onSent)
}

/** The trial ended unpaid (`paused`) or chat is switched off (`off`). */
class ChatPaused(val state: String) : Exception("chat_paused")
class ChatProblem(val status: Int, code: String) : Exception(code)

internal class ChatSession(val token: String, val expiresAt: Long, val json: JSONObject)

/** Talks to /v1/chat with an hour-long session from the chat key, renewed before it runs out. */
internal class ChatApi(
    endpoint: String,
    private val chatKey: String,
    private val installId: String,
    private val user: Triple<String, String?, Long?>?,
    private val http: ChatHttp,
    private val now: () -> Long = System::currentTimeMillis,
    private val deviceSecret: String? = null,
) {
    private val base = endpoint.trimEnd('/')
    private val lock = Mutex()
    private var session: ChatSession? = null

    /** The customer's chat notification switch, sent with each session. */
    @Volatile var notify = true

    val token get() = session?.token ?: ""

    /** Set by the messenger: the session then carries its features and works while chat is paused. */
    @Volatile var messenger = false
    private var askedAsMessenger = false

    val raw: JSONObject get() = session?.json ?: JSONObject()
    val paused get() = raw.optString("state") == "paused"
    val userId get() = user?.first

    private fun body(text: String) = runCatching { JSONObject(text) }.getOrDefault(JSONObject())

    suspend fun open(force: Boolean = false): ChatSession = lock.withLock {
        val asMessenger = messenger
        session?.takeIf { !force && askedAsMessenger == asMessenger && it.expiresAt - now() > 5 * 60_000 }?.let { return it }
        val payload = JSONObject().put("installId", installId).put("notify", notify)
        if (asMessenger) payload.put("client", JSONObject().put("messenger", 1))
        user?.let { (id, hash, exp) -> payload.put("userId", id); hash?.let { payload.put("userHash", it) }; exp?.let { payload.put("userHashExpiresAt", it) } }
        val (status, text) = http.send("POST", "$base/v1/chat/session", buildMap { put("authorization", "Bearer $chatKey"); put("content-type", "application/json"); deviceSecret?.let { put("x-engage-device-secret", it) } }, payload.toString())
        val b = body(text)
        if (status == 402) throw ChatPaused(b.optString("state", "paused"))
        if (status == 403 && b.optString("error") == "chat_not_enabled") throw ChatPaused("off")
        if (status != 200) throw ChatProblem(status, b.optString("error", "session_failed"))
        askedAsMessenger = asMessenger
        ChatSession(b.optString("token"), parseTime(b.optString("expiresAt")).time, b).also { session = it }
    }

    suspend fun call(method: String, path: String, payload: JSONObject? = null, retried: Boolean = false): JSONObject {
        open()
        if (paused && PAUSED_PATHS.none { path.startsWith(it) }) throw ChatPaused("paused")
        val headers = buildMap { put("authorization", "Bearer $token"); if (payload != null) put("content-type", "application/json") }
        val (status, text) = http.send(method, base + path, headers, payload?.toString())
        if (status == 401 && !retried) {
            open(force = true)
            return call(method, path, payload, true)
        }
        if (status == 402) throw ChatPaused("paused")
        if (status >= 300) throw ChatProblem(status, body(text).optString("error", "failed"))
        return body(text)
    }

    suspend fun messages(conversationId: String?, since: Int? = null, before: Int? = null): JSONObject {
        val q = listOfNotNull(conversationId?.let { "conversationId=${enc(it)}" }, since?.let { "since=$it" }, before?.let { "before=$it" }).joinToString("&")
        return call("GET", "/v1/chat/messages?$q")
    }

    /** Uploads straight to storage with a short-lived link; our servers never see the bytes. */
    suspend fun upload(conversationId: String?, kind: String, type: String, bytes: ByteArray, onSent: (Int) -> Unit = {}): Pair<String, String> {
        val link = call("POST", "/v1/chat/uploads", JSONObject().put("kind", kind).put("type", type).put("size", bytes.size).apply { conversationId?.let { put("conversationId", it) } })
        val status = http.putReporting(link.optString("url"), mapOf("content-type" to type), bytes, onSent)
        if (status >= 300) throw ChatProblem(status, "upload_failed")
        return link.optString("conversationId") to link.optString("key")
    }

    suspend fun mediaUrl(key: String): String? = call("GET", "/v1/chat/media?key=${enc(key)}").optStringOrNull("url")

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    private companion object {
        val PAUSED_PATHS = listOf("/v1/chat/state", "/v1/chat/inbox", "/v1/chat/tour", "/v1/chat/help")
    }
}
