package io.ftengage.chat.messenger

import android.content.Context
import io.ftengage.chat.ChatProblem
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder

/** The voice side of one call. `ftengage-calls` has one made from WebRTC: `EngageCallAudio`. */
interface CallAudio {
    /** Set by the messenger: true once voice flows, false when it drops. */
    var onConnected: ((Boolean) -> Unit)?
    fun start(iceServers: JSONArray, offerer: Boolean)
    fun handle(kind: String, data: String)
    fun mute(muted: Boolean)
    fun speaker(on: Boolean)
    fun close()
}

fun interface CallAudioFactory {
    fun create(context: Context, signal: (kind: String, data: String) -> Unit): CallAudio
}

enum class CallPhase { RINGING, CONNECTING, CONNECTED, ENDED, REFUSED }

data class CallState(
    val phase: CallPhase,
    val name: String,
    val refusal: String? = null,
    val muted: Boolean = false,
    val speaker: Boolean = false,
    val connectedAt: Long? = null,
)

/** One voice call on the chat session: rings or answers, carries signals, and tells the server when it ends. */
class MessengerCall(
    private val data: MessengerData,
    name: String,
    ringingId: String?,
    private val context: Context,
    private val factory: CallAudioFactory,
) {
    private val state = MutableStateFlow(CallState(if (ringingId != null) CallPhase.RINGING else CallPhase.CONNECTING, name))
    val snapshot: StateFlow<CallState> = state.asStateFlow()
    var callId: String? = ringingId
        private set
    private var audio: CallAudio? = null
    private var stopSignals: (() -> Unit)? = null

    private fun set(change: (CallState) -> CallState) {
        if (state.value.phase != CallPhase.ENDED) state.value = change(state.value)
    }

    private suspend fun action(id: String, action: String) = data.chat.api.call("POST", "/v1/chat/calls/${URLEncoder.encode(id, "UTF-8")}/$action", JSONObject())

    private suspend fun answered(id: String): JSONObject {
        var attempt = 0
        while (true) {
            try {
                return action(id, "answer")
            } catch (e: ChatProblem) {
                if (e.message != "not_ready" || attempt++ > 7) throw e
                delay(500)
            }
        }
    }

    private suspend fun open(place: suspend () -> Pair<JSONObject, Boolean>) {
        try {
            val (answer, offerer) = place()
            val id = callId ?: return
            val link = data.link ?: throw ChatProblem(0, "unavailable")
            val a = factory.create(context) { kind, payload -> link.send(SEND, JSONObject().put("c", id).put("k", kind).put("d", payload)) }
            audio = a
            a.onConnected = { on ->
                if (on) set { it.copy(phase = CallPhase.CONNECTED, connectedAt = it.connectedAt ?: System.currentTimeMillis()) }
                else set { it.copy(phase = CallPhase.CONNECTING) }
            }
            stopSignals = link.subscribe(WATCH, JSONObject().put("c", id), onEnd = {}) { d ->
                val s = d.optJSONObject("callSignals") ?: return@subscribe
                val kind = s.optString("kind")
                data.chat.scope.launch { if (kind == "hangup") end(remote = true) else audio?.handle(kind, s.optString("data")) }
            }
            a.start(answer.optJSONArray("iceServers") ?: JSONArray(), offerer)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            set { it.copy(phase = CallPhase.REFUSED, refusal = if (e is ChatProblem) e.message else "unavailable") }
            release()
        }
    }

    suspend fun start(conversationId: String) = open {
        val made = data.chat.api.call("POST", "/v1/chat/calls", JSONObject().put("conversationId", conversationId))
        val id = made.getJSONObject("call").getString("id")
        callId = id
        if (made.optBoolean("merged")) answered(id) to true else made to false
    }

    suspend fun answer() {
        set { it.copy(phase = CallPhase.CONNECTING) }
        open { answered(callId!!) to true }
    }

    fun mute(muted: Boolean) {
        audio?.mute(muted)
        set { it.copy(muted = muted) }
    }

    fun speaker(on: Boolean) {
        audio?.speaker(on)
        set { it.copy(speaker = on) }
    }

    private fun release() {
        stopSignals?.invoke()
        stopSignals = null
        audio?.close()
        audio = null
    }

    suspend fun end(remote: Boolean = false, action: String = "end") {
        val phase = state.value.phase
        if (phase == CallPhase.ENDED || phase == CallPhase.REFUSED) return
        set { it.copy(phase = CallPhase.ENDED) }
        val id = callId
        if (!remote && id != null) data.link?.send(SEND, JSONObject().put("c", id).put("k", "hangup").put("d", "{}"))
        release()
        if (id != null) runCatching { action(id, action) }
    }

    private companion object {
        const val SEND = "mutation (\$c: ID!, \$k: String!, \$d: String!) { sendCallSignal(callId: \$c, kind: \$k, data: \$d) }"
        const val WATCH = "subscription (\$c: ID!) { callSignals(callId: \$c) { kind data } }"
    }
}

/** What to say when a call cannot be placed. */
fun refusalText(code: String?): String = when (code) {
    "no_agent", "take_the_chat_first" -> "No one is on your chat yet. Send a message and call once a person joins."
    "minutes_used", "call_minutes_used" -> "Calls are not available right now. Please send a message."
    "recording_unavailable" -> "Calls cannot be recorded right now, so they are off."
    "calls_off", "customer_calls_off" -> "Calls are turned off. Please send a message."
    "rate_limited" -> "Too many calls. Please wait a minute."
    else -> "The call could not be connected. Please try again."
}
