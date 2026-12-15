package io.ftengage

import org.json.JSONObject
import java.io.IOException

/**
 * Sends every call to the API sealed through one endpoint. Falls back to plain calls only when the server has no key;
 * a key that cannot be fetched fails the call, so nothing is sent plain by accident.
 */
class SealedTransport(
    private val inner: EngageTransport,
    endpoint: String,
    private val clock: () -> Long = { System.currentTimeMillis() },
) : EngageTransport {
    private class Loaded(val key: EnvelopeKey, val skew: Long)

    private val root = endpoint.trimEnd('/')
    private val host = java.net.URL(root).let { "${it.host}:${if (it.port == -1) it.defaultPort else it.port}" }
    private val lock = Any()
    private var loaded: Loaded? = null
    private var off = false

    private fun key(fresh: Boolean): Loaded? = synchronized(lock) {
        if (off) return null
        if (!fresh) loaded?.let { return it }
        val (status, body) = inner.get("$root/v1/envelope/key", emptyMap())
        if (status == 404 || status == 0) {
            off = true
            return null
        }
        if (status != 200) throw IOException("envelope_key_unavailable")
        val j = JSONObject(body)
        val server = if (j.has("now")) j.getLong("now") else null
        val value = Loaded(EnvelopeKey(j.getString("kid"), fromBase64(j.getString("publicKey"))), server?.let { it - clock() } ?: 0L)
        loaded = value
        value
    }

    private fun mine(url: String): Boolean = runCatching { java.net.URL(url).let { "${it.host}:${if (it.port == -1) it.defaultPort else it.port}" } == host }.getOrDefault(false)

    fun sealed(method: String, url: String, headers: Map<String, String>, body: String?, retried: Boolean = false): Pair<Int, String> {
        if (!mine(url)) return plain(method, url, headers, body)
        val k = key(retried) ?: return plain(method, url, headers, body)
        val target = java.net.URL(url)
        val path = target.query?.let { "${target.path}?$it" } ?: target.path
        val sent = headers.filterKeys { it.lowercase() != "content-type" }.mapKeys { it.key.lowercase() }
        val call = sealEnvelope(k.key, method, path, sent, body, clock() + k.skew)
        val (status, wire) = inner.exchange("$root/v1/x", mapOf("content-type" to "application/json"), call.envelope)
        if (status != 200 || wire.isEmpty()) {
            if (!retried && status == 400) return sealed(method, url, headers, body, retried = true)
            return status to wire
        }
        val reply = JSONObject(wire)
        val answer = call.open(reply.getString("iv"), reply.getString("ct"))
        val text = if (answer.has("x")) answer.getString("x") else (answer.opt("b")?.toString() ?: "{}")
        return answer.getInt("s") to text
    }

    private fun plain(method: String, url: String, headers: Map<String, String>, body: String?): Pair<Int, String> =
        if (method == "GET") inner.get(url, headers) else inner.exchange(url, headers, body ?: "")

    override fun post(url: String, headers: Map<String, String>, body: String): Int = sealed("POST", url, headers, body).first

    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> = sealed("POST", url, headers, body)

    override fun get(url: String, headers: Map<String, String>): Pair<Int, String> = sealed("GET", url, headers, null)
}
