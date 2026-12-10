package io.ftengage

import android.content.Intent
import android.os.Handler
import android.os.Looper
import org.json.JSONObject
import java.net.URI
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Where a link wants to take the person: a screen of your app (`route` and `params`) or an address (`url`), with where
 * the link came from. `deferred` is true when the person tapped the link before installing the app.
 */
data class EngageDeepLink(
    val route: String? = null,
    val params: Map<String, String> = emptyMap(),
    val url: String? = null,
    val source: String? = null,
    val campaign: String? = null,
    val link: String? = null,
    val deferred: Boolean = false,
    val method: String? = null,
    /** "exact" for a click id or referrer, "probable" for a match by network and OS version. */
    val confidence: String = "exact",
) {
    internal companion object {
        fun parse(value: JSONObject?, confidence: String?, deferred: Boolean? = null): EngageDeepLink? {
            if (value == null) return null
            val route = value.optString("route").ifEmpty { null }
            val url = value.optString("url").ifEmpty { null }
            if (route == null && url == null) return null
            val params = LinkedHashMap<String, String>()
            value.optJSONObject("params")?.let { p -> p.keys().forEach { k -> params[k] = p.get(k).toString() } }
            return EngageDeepLink(
                route, params, url,
                value.optString("source").ifEmpty { null }, value.optString("campaign").ifEmpty { null }, value.optString("link").ifEmpty { null },
                deferred ?: value.optBoolean("deferred", false), value.optString("method").ifEmpty { null }, confidence?.ifEmpty { null } ?: "exact",
            )
        }
    }
}

internal class DeepLinks(private val storage: EngageStorage, private val now: () -> Long) {
    /** Runs the handler on the main thread. Tests replace it with a direct call. */
    internal var mainThread: (Runnable) -> Unit = { r -> runCatching { Handler(Looper.getMainLooper()).post(r) } }
    private var handler: ((EngageDeepLink) -> Unit)? = null
    private var buffered: EngageDeepLink? = null
    private val sending = AtomicBoolean(false)

    @Synchronized fun register(h: (EngageDeepLink) -> Unit) {
        handler = h
        val waiting = buffered
        buffered = null
        if (waiting != null) mainThread(Runnable { h(waiting) })
    }

    @Synchronized fun deliver(link: EngageDeepLink) {
        val h = handler
        if (h == null) buffered = link else mainThread(Runnable { h(link) })
    }

    fun begin() = sending.compareAndSet(false, true)
    fun end() = sending.set(false)

    class Pending(val url: String, val at: Long)

    @Synchronized fun pending(): Pending? = storage.get("pending_link")?.let { s ->
        runCatching { JSONObject(s).let { Pending(it.getString("url"), it.getLong("at")) } }.getOrNull()
    }

    @Synchronized fun setPending(p: Pending?) =
        storage.set("pending_link", p?.let { JSONObject().put("url", it.url).put("at", it.at).toString() })

    @Synchronized private fun seen(): List<Pair<String, Long>> {
        val cutoff = now() - 600_000
        val raw = storage.get("deep_links.seen") ?: return emptyList()
        return runCatching {
            val a = org.json.JSONArray(raw)
            (0 until a.length()).map { a.getJSONObject(it).let { o -> o.getString("url") to o.getLong("at") } }.filter { it.second > cutoff }
        }.getOrDefault(emptyList())
    }

    @Synchronized fun recentlyDelivered(url: String) = seen().any { it.first == url }

    @Synchronized fun remember(url: String) {
        val list = (seen().filter { it.first != url } + (url to now())).takeLast(20)
        val a = org.json.JSONArray()
        list.forEach { a.put(JSONObject().put("url", it.first).put("at", it.second)) }
        storage.set("deep_links.seen", a.toString())
    }

    /** Only `https` addresses with a host are links this SDK reports. */
    fun acceptable(url: String): Boolean = runCatching {
        val u = URI(url)
        u.scheme.equals("https", ignoreCase = true) && !u.host.isNullOrEmpty()
    }.getOrDefault(false)

    fun urlOf(intent: Intent?): String? = if (intent?.action == Intent.ACTION_VIEW) intent.data?.toString() else null
}
