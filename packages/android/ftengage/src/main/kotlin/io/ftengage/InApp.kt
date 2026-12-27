package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import java.net.URI
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

enum class InAppLayout { MODAL, BANNER }
enum class InAppPosition(val wire: String) { TOP("top"), CENTER("center"), BOTTOM("bottom") }
enum class InAppPart(val wire: String) { IMAGE("image"), TITLE("title"), BODY("body"), BUTTON("button") }

/** A message to show inside the app, as the server sent it. */
data class InAppMessage(
    val id: String,
    val triggerEvent: String,
    val triggerScreen: String?,
    val layout: InAppLayout,
    val position: InAppPosition,
    val parts: List<InAppPart>,
    val title: String,
    val body: String,
    val buttonLabel: String?,
    val actionUrl: String?,
    val imageUrl: String?,
    val delayMs: Long,
    val maxShows: Int,
    val minHoursBetween: Int,
    val updatedAt: Long?,
    val direct: Boolean,
    /** 0 to 100; the higher one is offered first when several match. */
    val priority: Int = 50,
    /** True when this person is in the holdout: the message is never shown and the server is told once. */
    val holdout: Boolean = false,
    /** The version 2 design, or null when the server sent the plain card (or an older server did). */
    val design: InAppDesign? = null,
    /** The place inside your screens this message fills, instead of showing over the app. */
    val slot: String? = null,
    /** Not a promotion: never held back, and not counted towards the daily pop-up limit. */
    val essential: Boolean = false,
) {
    val designPages: Int get() = design?.pages?.size ?: 0

    companion object {
        private fun time(raw: String): Long? = listOf("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'").firstNotNullOfOrNull { pattern ->
            runCatching { SimpleDateFormat(pattern, Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.parse(raw)?.time }.getOrNull()
        }

        private fun https(raw: Any?): String? {
            if (raw !is String) return null
            val uri = runCatching { URI(raw) }.getOrNull() ?: return null
            return if (uri.scheme == "https" && !uri.host.isNullOrEmpty()) raw else null
        }

        /** Reads one message from the feed, or null when it is not well formed. */
        fun parse(raw: Any?): InAppMessage? {
            val j = raw as? JSONObject ?: return null
            val trigger = j.optJSONObject("trigger") ?: return null
            val id = j.opt("id") as? String ?: return null
            val event = trigger.opt("event") as? String ?: return null
            val title = j.opt("title") as? String ?: return null
            val body = j.opt("body") as? String ?: return null
            val layout = if (j.optString("layout") == "banner") InAppLayout.BANNER else InAppLayout.MODAL
            val image = https(j.opt("imageUrl"))
            val label = (j.opt("buttonLabel") as? String)?.takeIf { it.isNotEmpty() }
            val order = j.optJSONArray("blocks")?.let { a -> (0 until a.length()).mapNotNull { i -> InAppPart.entries.firstOrNull { it.wire == a.opt(i) } } } ?: InAppPart.entries
            val parts = order.filter { (it != InAppPart.IMAGE || image != null) && (it != InAppPart.BUTTON || label != null) }.toMutableList()
            for (p in listOf(InAppPart.TITLE, InAppPart.BODY)) if (p !in parts) parts += p
            val position = InAppPosition.entries.firstOrNull { it.wire == j.opt("position") } ?: if (layout == InAppLayout.MODAL) InAppPosition.CENTER else InAppPosition.TOP
            fun int(k: String, lo: Int, hi: Int, fallback: Int) = (j.opt(k) as? Int)?.coerceIn(lo, hi) ?: fallback
            return InAppMessage(
                id, event, trigger.opt("screen") as? String, layout, position, parts, title, body, label, j.opt("actionUrl") as? String, image,
                int("delaySeconds", 0, 60, 0) * 1000L, int("maxShows", 1, 20, 1), int("minHoursBetween", 0, 720, 24),
                (j.opt("updatedAt") as? String)?.let(::time), j.optBoolean("direct", false),
                int("priority", 0, 100, 50), j.optBoolean("holdout", false), InAppDesign.parse(j.optJSONObject("design")),
                (j.opt("slot") as? String)?.takeIf(::isSlotId), j.optBoolean("essential", false),
            )
        }

        internal fun parseFeed(body: String?): List<InAppMessage>? {
            if (body == null) return null
            val list = runCatching { JSONObject(body).getJSONArray("messages") }.getOrNull() ?: return null
            return (0 until list.length()).mapNotNull { parse(list.opt(it)) }
        }
    }
}

private val SLOT_ID = Regex("^[a-z][a-z0-9_]{0,39}$")

/** An id a slot can have: up to 40 lower-case letters, digits and underscores, starting with a letter. */
fun isSlotId(id: String): Boolean = SLOT_ID.matches(id)

private val scheduler = Executors.newSingleThreadScheduledExecutor { r -> Thread(r, "ft-engage-inapp").apply { isDaemon = true } }

/**
 * Decides on the device which in-app message to show and when, the same way on every platform. Live messages are
 * kept on the device so they still appear offline. Only one message is on screen at a time.
 */
class InAppEngine(
    private val storage: EngageStorage,
    private val now: () -> Long,
    private val deliver: (() -> Unit) -> Unit = { it() },
    private val schedule: (Long, () -> Unit) -> Unit = { ms, work -> scheduler.schedule(work, ms, TimeUnit.MILLISECONDS) },
) {
    private var list: List<InAppMessage> = InAppMessage.parseFeed(storage.get("inapp.messages")) ?: emptyList()
    private val history = HashMap<String, Pair<Int, Long>>()
    private val held = HashSet<String>().apply {
        runCatching { JSONArray(storage.get("inapp.held") ?: "[]") }.getOrNull()?.let { a -> for (i in 0 until a.length()) add(a.optString(i)) }
    }
    private var onScreen: String? = null
    private var waiting = false
    private var fetchedAt = 0L
    private val listeners = LinkedHashMap<Int, (InAppMessage) -> Unit>()
    private var nextListener = 0
    internal var report: (String, Map<String, String>) -> Unit = { _, _ -> }
    internal var fetcher: () -> String? = { null }
    var refreshEveryMs = 300_000L
    private val changes = LinkedHashMap<Int, () -> Unit>()
    /** Slot messages the person closed. They are not offered again. */
    private val gone = HashSet<String>().apply {
        runCatching { JSONArray(storage.get("inapp.gone") ?: "[]") }.getOrNull()?.let { a -> for (i in 0 until a.length()) add(a.optString(i)) }
    }
    /** The session in which each slot message was last counted as shown. */
    private val viewed = HashMap<String, String>()
    private var turn = 0
    private val calm = InAppCalm(storage, now)
    private var showing: InAppMessage? = null
    private val withdrawals = LinkedHashMap<Int, (InAppMessage) -> Unit>()
    internal var session: String? = null
        @Synchronized set
    /** False while consent is required and not granted: a slot then draws nothing. */
    internal var consented = true
        set(value) {
            val differs = synchronized(this) { (field != value).also { field = value } }
            if (differs) changed()
        }

    init {
        storage.get("inapp.history")?.let { saved ->
            runCatching { JSONObject(saved) }.getOrNull()?.let { j ->
                for (k in j.keys()) j.optJSONObject(k)?.let { history[k] = it.optInt("shows") to it.optLong("last") }
            }
        }
    }

    val messages: List<InAppMessage> @Synchronized get() = list

    /** Fetches the live messages, at most once per [refreshEveryMs] unless forced. Blocks; call off the main thread. */
    fun refresh(force: Boolean = false) {
        val (mine, fetch) = synchronized(this) {
            val t = now()
            if (!force && fetchedAt != 0L && t - fetchedAt < refreshEveryMs) return
            fetchedAt = t
            ++turn to fetcher
        }
        val body = runCatching { fetch() }.getOrNull() ?: return
        val parsed = InAppMessage.parseFeed(body) ?: return
        // An answer that arrives after a newer request's is out of date.
        synchronized(this) {
            if (mine != turn) return
            list = parsed
            calm.read(body)
        }
        storage.set("inapp.messages", body)
        changed()
        offerDirect()
    }

    /**
     * Called with every tracked event. Offers at most one matching message: the highest priority first, then the most
     * recently updated. A message the person is held back from is never offered; the server hears about it once.
     */
    fun onEvent(name: String, screen: String?) {
        var heldNow: List<String> = emptyList()
        screen?.let { screenChanged(it) }
        if (name.startsWith("inapp.")) return
        if (synchronized(this) { calm.note(name) }) changed()
        val pick = synchronized(this) {
            if (onScreen != null || waiting) return
            val t = now()
            val ordered = list.filter { it.slot == null && it.triggerEvent == name && (it.triggerScreen == null || it.triggerScreen == screen) && allowed(it, t) }
                .sortedWith(compareByDescending<InAppMessage> { it.priority }.thenByDescending { it.updatedAt ?: t })
            heldNow = ordered.filter { it.holdout && held.add(it.id) }.map { it.id }
            if (heldNow.isNotEmpty()) storage.set("inapp.held", JSONArray(held.toList()).toString())
            ordered.firstOrNull { !it.holdout }?.also { waiting = true }
        }
        for (id in heldNow) report("inapp.held", mapOf("message" to id))
        if (pick == null) return
        val go = {
            val ready = synchronized(this) { waiting = false; onScreen == null && calm.allowsPopup(pick.essential) }
            if (ready) offer(pick)
        }
        if (pick.delayMs > 0) schedule(pick.delayMs, go) else go()
    }

    /** Listen for messages to draw. Returns a function that stops listening. */
    @Synchronized fun subscribe(listener: (InAppMessage) -> Unit): () -> Unit {
        val id = nextListener++
        listeners[id] = listener
        return { synchronized(this) { listeners.remove(id) } }
    }

    /** Screens where nothing shows, besides those marked in the console. Use the names you report as screens. */
    var sensitiveScreens: Set<String>
        get() = synchronized(this) { calm.appScreens }
        set(value) = quieten { calm.appScreens = value.toSet() }

    /** The person is now on [name]. */
    fun screenChanged(name: String) = quieten { calm.screen = name }

    /** A payment just failed: promotions wait if the console says so. */
    fun paymentFailed() {
        synchronized(this) { calm.paymentFailed() }
        changed()
    }

    /** Listen for a message on screen that must be taken down, because the person reached a marked screen. */
    @Synchronized fun onWithdraw(listener: (InAppMessage) -> Unit): () -> Unit {
        val id = nextListener++
        withdrawals[id] = listener
        return { synchronized(this) { withdrawals.remove(id) } }
    }

    private fun quieten(change: () -> Unit) {
        var gone: InAppMessage? = null
        val (flipped, targets) = synchronized(this) {
            val was = calm.sensitive
            change()
            if (calm.sensitive && !was) {
                gone = showing
                if (gone != null) {
                    showing = null
                    onScreen = null
                }
            }
            (was != calm.sensitive) to withdrawals.values.toList()
        }
        gone?.let { m -> for (listener in targets) deliver { listener(m) } }
        if (flipped) changed()
    }

    fun shown(m: InAppMessage) {
        val saved = synchronized(this) {
            if (!m.essential && m.slot == null) calm.popupShown()
            val seen = history[m.id]
            history[m.id] = ((seen?.first ?: 0) + 1) to now()
            JSONObject().also { j -> history.forEach { (k, v) -> j.put(k, JSONObject().put("shows", v.first).put("last", v.second)) } }.toString()
        }
        storage.set("inapp.history", saved)
        report("inapp.shown", mapOf("message" to m.id))
    }

    /** Reports the first tap on a message that stays open (a page change, a copy), without closing it. */
    fun tapped(m: InAppMessage) = report("inapp.clicked", mapOf("message" to m.id))

    /** The message closed after it was already reported as tapped. */
    fun finished(m: InAppMessage) = synchronized(this) { free(m) }

    fun clicked(m: InAppMessage) = close("inapp.clicked", m)
    fun dismissed(m: InAppMessage) = close("inapp.dismissed", m)

    fun forget() {
        synchronized(this) {
            list = emptyList()
            history.clear()
            held.clear()
            gone.clear()
            viewed.clear()
            onScreen = null
            showing = null
            calm.forget()
        }
        storage.set("inapp.gone", null)
        storage.set("inapp.held", null)
        storage.set("inapp.messages", null)
        storage.set("inapp.history", null)
        changed()
    }

    /** Called when the messages change, for what stays on screen such as a slot. Returns a function that stops it. */
    @Synchronized fun onChange(listener: () -> Unit): () -> Unit {
        val id = nextListener++
        changes[id] = listener
        return { synchronized(this) { changes.remove(id) } }
    }

    /**
     * The message that fills [slot] now: the highest priority one the person has not closed, ties going to the most
     * recently updated. It has no trigger or show limit. Held-back messages are reported once and passed over.
     */
    fun slotMessage(slot: String): InAppMessage? {
        val heldNow = ArrayList<String>()
        val found = synchronized(this) {
            if (!consented) return null
            val matching = list.filter { m ->
                m.slot == slot && m.id !in gone && calm.allowsSlot(m.essential) && m.design?.let { it.pages.isNotEmpty() && (it.layout == "banner" || it.layout == "carousel") } == true
            }.sortedWith(compareByDescending<InAppMessage> { it.priority }.thenByDescending { it.updatedAt ?: 0L })
            val pick = matching.firstOrNull { m ->
                if (m.holdout && held.add(m.id)) heldNow += m.id
                !m.holdout
            }
            if (heldNow.isNotEmpty()) storage.set("inapp.held", JSONArray(held.toList()).toString())
            pick
        }
        for (id in heldNow) report("inapp.held", mapOf("message" to id))
        return found
    }

    /** A slot's message came into view: counted once per session for each message. */
    fun slotShown(m: InAppMessage) {
        synchronized(this) {
            val now = session ?: ""
            if (viewed[m.id] == now) return
            viewed[m.id] = now
        }
        report("inapp.shown", mapOf("message" to m.id))
    }

    /** A tap inside a slot's message. */
    internal fun slotTapped(m: InAppMessage, button: String?) =
        report("inapp.clicked", if (button.isNullOrEmpty()) mapOf("message" to m.id) else mapOf("message" to m.id, "button" to button.take(60)))

    /** A slot's message was closed: it is not offered again. [tapped] when a tap was already reported. */
    fun slotClosed(m: InAppMessage, tapped: Boolean = false) {
        synchronized(this) {
            gone.add(m.id)
            storage.set("inapp.gone", JSONArray(gone.toList()).toString())
        }
        if (!tapped) report("inapp.dismissed", mapOf("message" to m.id))
        changed()
    }

    private fun changed() {
        val targets = synchronized(this) { changes.values.toList() }
        for (listener in targets) deliver { listener() }
    }

    private fun close(name: String, m: InAppMessage) {
        synchronized(this) { free(m) }
        report(name, mapOf("message" to m.id))
    }

    private fun free(m: InAppMessage) {
        if (onScreen != m.id) return
        onScreen = null
        showing = null
    }

    private fun allowed(m: InAppMessage, t: Long): Boolean {
        if (m.slot == null && !calm.allowsPopup(m.essential)) return false
        val seen = history[m.id] ?: return true
        if (seen.first >= m.maxShows) return false
        return t - seen.second >= m.minHoursBetween * 3_600_000L
    }

    /**
     * Shows Edge AI help for the error the person keeps hitting, built on the device so it works offline. Each kind of
     * help shows at most once a day.
     */
    fun offerHelp(code: String, help: HelpText) {
        val id = "help_$code"
        synchronized(this) {
            if (onScreen != null || waiting || calm.sensitive) return
            val seen = history[id]
            if (seen != null && now() - seen.second < 24 * 3_600_000L) return
        }
        offer(
            InAppMessage(
                id = id, triggerEvent = "ui.struggle", triggerScreen = null, layout = InAppLayout.BANNER, position = InAppPosition.BOTTOM,
                parts = listOf(InAppPart.TITLE, InAppPart.BODY), title = help.title, body = help.body, buttonLabel = null, actionUrl = null,
                imageUrl = null, delayMs = 0, maxShows = 1, minHoursBetween = 24, updatedAt = null, direct = false, essential = true,
            ),
        )
    }

    private fun offerDirect() {
        val pick = synchronized(this) {
            if (onScreen != null || waiting) return
            val t = now()
            list.firstOrNull { it.direct && it.slot == null && allowed(it, t) }
        } ?: return
        offer(pick)
    }

    private fun offer(m: InAppMessage) {
        val targets = synchronized(this) {
            if (listeners.isEmpty()) return
            onScreen = m.id
            showing = m
            listeners.values.toList()
        }
        for (listener in targets) deliver { listener(m) }
    }
}

