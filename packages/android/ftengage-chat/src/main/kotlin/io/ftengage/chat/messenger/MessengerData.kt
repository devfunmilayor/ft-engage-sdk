package io.ftengage.chat.messenger

import io.ftengage.Inbox
import io.ftengage.chat.ChatLink
import io.ftengage.chat.ChatPaused
import io.ftengage.chat.ChatProblem
import io.ftengage.chat.ChatTheme
import io.ftengage.chat.FtEngageChat
import io.ftengage.chat.optStringOrNull
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import kotlin.math.min
import kotlin.random.Random

/**
 * What the messenger shows besides the open thread: features, badges, past chats, calls and updates. Nothing is polled:
 * `chatOverview` says which part changed and only that part is read again.
 */
class MessengerData(
    val chat: FtEngageChat,
    private val jitter: () -> Long = { Random.nextLong(3000) },
    private val presenceMs: Long = 90_000,
) {
    private val state = MutableStateFlow(MessengerSnapshot())
    val snapshot: StateFlow<MessengerSnapshot> = state.asStateFlow()

    private val scope = CoroutineScope(chat.scope.coroutineContext + SupervisorJob(chat.scope.coroutineContext.job))
    private val dirty = mutableSetOf<String>()
    private var later: Job? = null
    private var teamStale: Job? = null
    private var agentsStale: Job? = null
    private var again: Job? = null
    private var stopOverview: (() -> Unit)? = null
    private var drops = 0
    private var disposed = false
    /** The server refused the lists of this customer, whatever else it answers. */
    private var listRefused = false
    private var searches = 0
    internal val link: ChatLink? = chat.liveEndpoint?.let { url -> ChatLink(url, chat.seal) { chat.api.token } }

    init {
        chat.api.messenger = true
    }

    private fun set(change: (MessengerSnapshot) -> MessengerSnapshot) {
        if (disposed) return
        val next = change(state.value)
        state.value = if (listRefused && next.status == "ready") next.copy(status = "signin") else next
    }

    suspend fun start() {
        loadPins()
        chat.refresh()
        loadState()
        pushTour()
        listen()
    }

    /** Reads everything again, for the "Try again" button. */
    suspend fun reload() {
        chat.refresh()
        loadState()
        if (state.value.features.history) loadHistory()
    }

    private fun listen() {
        stopOverview?.invoke()
        stopOverview = null
        val l = link ?: return
        if (disposed || chat.api.token.isEmpty()) return
        stopOverview = l.subscribe("subscription { chatOverview }", JSONObject(), onEnd = {
            scope.launch {
                again?.cancel()
                again = scope.launch {
                    delay(min(60_000L, 3000L shl min(drops++, 5)))
                    listen()
                }
            }
        }) { data ->
            val changed = data.optJSONObject("chatOverview")?.optJSONArray("changed") ?: return@subscribe
            scope.launch {
                drops = 0
                overview(List(changed.length()) { changed.optString(it) })
            }
        }
    }

    /** A push said these parts changed. Company-wide ones wait a little so every open app does not read at once. */
    internal fun overview(changed: List<String>) {
        dirty += changed
        later?.cancel()
        val shared = changed.all { it == "settings" || it == "presence" }
        later = scope.launch {
            if (shared) delay(jitter())
            apply()
        }
    }

    private suspend fun apply() {
        if (dirty.isEmpty()) return
        val areas = dirty.toMutableSet()
        dirty.clear()
        if ("settings" in areas && (chat.api.paused || state.value.status == "paused")) {
            chat.reopen()
            listen()
            areas += listOf("chats", "calls", "inbox", "tour")
        }
        loadState()
        val f = state.value.features
        if ("chats" in areas) {
            if (f.history) loadHistory()
            chat.refresh()
        }
        if ("calls" in areas && f.calls && f.history) loadCalls()
        if ("inbox" in areas && f.inbox) loadInbox()
        if ("tickets" in areas && f.tickets) {
            set { it.copy(ticketsChanged = it.ticketsChanged + 1) }
            if (state.value.tickets != null) loadTickets()
        }
        if ("tour" in areas) pushTour()
    }

    private fun signInNeeded(e: Exception) = e is ChatProblem && (e.message == "identity_required" || e.message == "device_proof_required")

    private suspend fun guard(work: suspend () -> Unit) {
        try {
            work()
            set { if (it.status == "offline" || it.status == "loading" || it.status == "signin") it.copy(status = "ready") else it }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            when {
                e is ChatPaused -> set { it.copy(status = "paused") }
                signInNeeded(e) -> {
                    listRefused = true
                    set { it.copy(status = "signin") }
                }
                e is ChatProblem && e.message.orEmpty().endsWith("_off") -> loadState()
                e is ChatProblem && (e.status == 404 || e.status == 501) -> set { it.copy(status = "ready") }
                else -> set { it.copy(status = "offline") }
            }
        }
    }

    suspend fun loadState() {
        try {
            applyState(chat.api.call("GET", "/v1/chat/state"))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            when {
                e is ChatPaused -> set { it.copy(status = "paused") }
                signInNeeded(e) -> set { it.copy(status = "signin") }
                e is ChatProblem && chat.api.token.isNotEmpty() -> {
                    if (chat.api.raw.has("features")) applyState(chat.api.raw)
                    set { it.copy(status = if (e.status >= 500) "offline" else "ready") }
                }
                else -> set { it.copy(status = "offline") }
            }
        }
    }

    private fun JSONObject.count(k: String) = opt(k).let { if (it is Number) it.toInt() else null }

    private fun applyState(j: JSONObject) {
        val f = j.optJSONObject("features")
        val b = j.optJSONObject("badges")
        val team = j.optJSONObject("team")
        set {
            it.copy(
                status = if (j.optString("state") == "paused") "paused" else "ready",
                theme = j.optJSONObject("theme")?.let(ChatTheme::from) ?: it.theme,
                features = f?.let(MessengerFeatures::from) ?: it.features,
                badges = b?.let { x -> Badges(x.count("chats"), x.count("missedCalls"), x.count("inbox")) } ?: it.badges,
                call = if (j.has("call")) ActiveCall.from(j.optJSONObject("call")) else it.call,
                teamOnline = team?.opt("online") as? Boolean,
            )
        }
        teamStale?.cancel()
        if (state.value.teamOnline != null) teamStale = scope.launch {
            delay(presenceMs)
            set { it.copy(teamOnline = null) }
        }
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    suspend fun loadHistory(query: String = state.value.query, more: Boolean = false) = guard {
        val q = listOfNotNull(query.takeIf { it.isNotEmpty() }?.let { "q=${enc(it)}" }, state.value.historyCursor?.takeIf { more }?.let { "cursor=${enc(it)}" }).joinToString("&")
        val asked = ++searches
        val j = chat.api.call("GET", "/v1/chat/history" + if (q.isEmpty()) "" else "?$q")
        if (asked != searches) return@guard
        val chats = j.optJSONArray("chats").objects().map(HistoryItem::from)
        listRefused = false
        set { it.copy(query = query, history = if (more) it.history.orEmpty() + chats else chats, historyCursor = j.optStringOrNull("nextCursor")) }
        agentsStale?.cancel()
        agentsStale = scope.launch {
            delay(presenceMs)
            set { s -> s.copy(history = s.history?.map { it.copy(agentOnline = null) }) }
        }
    }

    suspend fun loadTickets(more: Boolean = false) {
        set { it.copy(ticketsFailed = false) }
        try {
            val cursor = state.value.ticketsCursor?.takeIf { more }?.let { "?cursor=${enc(it)}" }.orEmpty()
            val j = chat.api.call("GET", "/v1/chat/tickets$cursor")
            val tickets = j.optJSONArray("tickets").objects().map(TicketItem::from)
            set { it.copy(tickets = if (more) it.tickets.orEmpty() + tickets else tickets, ticketsCursor = j.optStringOrNull("nextCursor")) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (e is ChatProblem && e.message == "tickets_off") loadState() else set { it.copy(ticketsFailed = true) }
        }
    }

    /** One ticket with its timeline, or null when it cannot be read now. */
    suspend fun ticket(id: String): TicketItem? = try {
        TicketItem.from(chat.api.call("GET", "/v1/chat/tickets/${enc(id)}"))
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    suspend fun loadCalls(filter: CallFilter = state.value.filter, more: Boolean = false) = guard {
        if (filter != state.value.filter) set { it.copy(filter = filter, calls = emptyList()) }
        val cursor = state.value.callsCursor?.takeIf { more }?.let { "&cursor=${enc(it)}" }.orEmpty()
        val j = chat.api.call("GET", "/v1/chat/calls?filter=${filter.key}$cursor")
        if (state.value.filter != filter) return@guard
        val calls = j.optJSONArray("calls").objects().map(CallItem::from)
        listRefused = false
        set { it.copy(calls = if (more) it.calls.orEmpty() + calls else calls, callsCursor = j.optStringOrNull("nextCursor")) }
    }

    suspend fun seeCalls() = guard {
        if ((state.value.badges.missedCalls ?: 0) == 0) return@guard
        chat.api.call("POST", "/v1/chat/calls/seen", JSONObject())
        set { it.copy(badges = it.badges.copy(missedCalls = 0)) }
    }

    suspend fun loadInbox() = guard {
        try {
            val parsed = Inbox.parse(chat.api.call("GET", "/v1/chat/inbox").toString())
            set { it.copy(inbox = parsed?.messages.orEmpty(), inboxSignIn = false) }
        } catch (e: ChatProblem) {
            if (!signInNeeded(e) || chat.api.token.isEmpty()) throw e
            set { it.copy(inbox = emptyList(), inboxSignIn = true) }
        }
    }

    suspend fun readInbox(ids: List<String>) {
        if (ids.isEmpty()) return
        set { s ->
            val inbox = s.inbox.orEmpty().map { if (it.id in ids) it.copy(read = true) else it }
            s.copy(inbox = inbox, badges = s.badges.copy(inbox = s.badges.inbox?.let { inbox.count { m -> !m.read } }))
        }
        guard { ids.chunked(100).forEach { chat.api.call("POST", "/v1/chat/inbox/read", JSONObject().put("ids", JSONArray(it))) } }
    }

    private val pinsKey get() = "messenger.pins.${chat.api.userId.orEmpty()}"

    private fun loadPins() {
        val a = chat.store.get(pinsKey)?.let { runCatching { JSONArray(it) }.getOrNull() } ?: return
        set { it.copy(pins = List(a.length()) { i -> a.optString(i) }.toSet()) }
    }

    /** Silences one chat on this device. Shown at once and put back if refused. */
    suspend fun setChatMuted(conversationId: String, muted: Boolean): Boolean {
        fun show(on: Boolean) = set {
            it.copy(features = it.features.copy(mutedChats = if (on) it.features.mutedChats + conversationId else it.features.mutedChats - conversationId))
        }
        show(muted)
        return try {
            chat.api.call("PUT", "/v1/chat/conversations/${enc(conversationId)}/mute", JSONObject().put("muted", muted))
            true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            show(!muted)
            false
        }
    }

    /** Asks for a copy by email. Returns the line to show the customer. */
    suspend fun emailChat(conversationId: String): String = try {
        chat.api.call("POST", "/v1/chat/conversations/${enc(conversationId)}/email", JSONObject())
        "Sent. Check your email."
    } catch (e: CancellationException) {
        throw e
    } catch (e: ChatProblem) {
        when (e.message) {
            "no_email" -> "There is no email address on your account."
            "rate_limited" -> "A copy was sent a little while ago. Try again later."
            else -> "The copy could not be sent."
        }
    } catch (e: Exception) {
        "The copy could not be sent. Check your network."
    }

    /** The Help tab fed by the articles the team published, for an app with no source of its own. */
    val servedHelp: EngageHelpSource = object : EngageHelpSource {
        override suspend fun search(query: String): List<HelpArticle> {
            val path = if (query.isEmpty()) "/v1/chat/help" else "/v1/chat/help?q=${enc(query)}"
            val found = chat.api.call("GET", path).optJSONArray(if (query.isEmpty()) "mostRead" else "articles") ?: return emptyList()
            return (0 until found.length()).mapNotNull { found.optJSONObject(it) }.map(::article)
        }

        override suspend fun article(articleId: String): HelpArticle = article(chat.api.call("GET", "/v1/chat/help/${enc(articleId)}"))

        override suspend fun helpful(articleId: String, yes: Boolean) {
            chat.api.call("POST", "/v1/chat/help/${enc(articleId)}/feedback", JSONObject().put("helpful", yes))
        }
    }

    private fun lines(a: JSONArray?) = a?.let { (0 until it.length()).map(it::optString) }.orEmpty()

    private fun article(o: JSONObject) = HelpArticle(
        o.optString("id"), o.optString("title"), o.optString("topic"), o.optString("summary"), lines(o.optJSONArray("steps")), lines(o.optJSONArray("body")),
    )

    /** Keeps a chat at the top of the list on this device. */
    fun togglePin(conversationId: String) {
        set { it.copy(pins = if (conversationId in it.pins) it.pins - conversationId else it.pins + conversationId) }
        chat.store.set(pinsKey, JSONArray(state.value.pins.toList()).toString())
    }

    private val tourKey get() = "messenger.tour.${chat.api.userId.orEmpty()}"

    private fun tour() = chat.store.get(tourKey)?.let { runCatching { JSONObject(it) }.getOrNull() }

    /** `completed` or `skipped`; saved on the device first, so it works offline. */
    suspend fun saveTour(status: String, step: Int) {
        chat.store.set(tourKey, JSONObject().put("version", state.value.features.walkthrough.version).put("status", status).put("step", step).put("synced", false).toString())
        pushTour()
    }

    private suspend fun pushTour() {
        val t = tour() ?: return
        if (t.optBoolean("synced")) return
        try {
            chat.api.call("PUT", "/v1/chat/tour", JSONObject().put("version", t.optInt("version")).put("status", t.optString("status")).put("step", t.optInt("step")))
            chat.store.set(tourKey, t.put("synced", true).toString())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return
        }
    }

    fun tourDue(): Boolean {
        val w = state.value.features.walkthrough
        if (!w.on || w.done) return false
        return (tour()?.optInt("version") ?: 0) < w.version
    }

    fun dispose() {
        disposed = true
        stopOverview?.invoke()
        scope.cancel()
    }
}
