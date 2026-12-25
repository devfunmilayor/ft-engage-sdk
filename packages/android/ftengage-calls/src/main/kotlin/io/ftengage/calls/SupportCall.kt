package io.ftengage.calls

import android.content.Context
import io.ftengage.FtEngage
import io.ftengage.answerSupportCall
import io.ftengage.endSupportCall
import io.ftengage.placeSupportCall
import org.json.JSONArray
import org.json.JSONObject
import org.webrtc.AudioTrack
import org.webrtc.DataChannel
import org.webrtc.IceCandidate
import org.webrtc.MediaConstraints
import org.webrtc.MediaStream
import org.webrtc.PeerConnection
import org.webrtc.PeerConnectionFactory
import org.webrtc.RtpReceiver
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription

/**
 * A voice call with the app's team on the customer's chat, peer to peer over WebRTC. Start one with
 * [SupportCall.call], or answer the agent's ringing call (`chat.call` in the live chat) with [SupportCall.answer].
 * Ask for RECORD_AUDIO at runtime first, and call these off the main thread.
 */
class SupportCall private constructor(private val engage: FtEngage, private val link: LiveLink, val callId: String) : PeerConnection.Observer {
    private var pc: PeerConnection? = null
    private var track: AudioTrack? = null
    private var stop: (() -> Unit)? = null
    private val pending = mutableListOf<IceCandidate>()
    private var ended = false

    /** Called once when the call ends, from either side. */
    var onEnd: (() -> Unit)? = null

    /** Called when the team raises (true) or lowers (false) a hand on the call. */
    var onTeamHand: ((Boolean) -> Unit)? = null

    companion object {
        private const val SEND = "mutation (\$c: ID!, \$k: String!, \$d: String!) { sendCallSignal(callId: \$c, kind: \$k, data: \$d) }"
        private const val WATCH = "subscription (\$c: ID!) { callSignals(callId: \$c) { kind data } }"
        @Volatile private var factory: PeerConnectionFactory? = null

        private fun factory(context: Context): PeerConnectionFactory = factory ?: synchronized(this) {
            factory ?: run {
                PeerConnectionFactory.initialize(PeerConnectionFactory.InitializationOptions.builder(context.applicationContext).createInitializationOptions())
                PeerConnectionFactory.builder().createPeerConnectionFactory().also { factory = it }
            }
        }

        private fun link(engage: FtEngage): LiveLink? = engage.config.liveEndpoint?.let { LiveLink(it, engage.config.publicKey, engage.installId, engage.config.seal, engage.deviceSecret) }

        /** Calls the team. Null without liveEndpoint or when the chat has no agent yet. */
        fun call(context: Context, engage: FtEngage): SupportCall? {
            val link = link(engage) ?: return null
            val placed = engage.placeSupportCall() ?: return null
            if (placed.merged) return answer(context, engage, placed.callId)
            return SupportCall(engage, link, placed.callId).also { it.start(factory(context), placed.iceServers, offerer = false) }
        }

        /** Answers the agent's ringing call. */
        fun answer(context: Context, engage: FtEngage, callId: String): SupportCall? {
            val link = link(engage) ?: return null
            val ice = engage.answerSupportCall(callId) ?: return null
            return SupportCall(engage, link, callId).also { it.start(factory(context), ice, offerer = true) }
        }
    }

    private fun signal(kind: String, data: JSONObject) {
        link.send(SEND, JSONObject().put("c", callId).put("k", kind).put("d", data.toString()))
    }

    private open class Sdp : SdpObserver {
        override fun onCreateSuccess(sdp: SessionDescription) {}
        override fun onSetSuccess() {}
        override fun onCreateFailure(error: String?) {}
        override fun onSetFailure(error: String?) {}
    }

    private fun start(f: PeerConnectionFactory, iceJson: String, offerer: Boolean) {
        val servers = JSONArray(iceJson).let { a ->
            (0 until a.length()).map { i ->
                val s = a.getJSONObject(i)
                val urls = s.optJSONArray("urls")?.let { u -> (0 until u.length()).map { u.getString(it) } } ?: emptyList()
                PeerConnection.IceServer.builder(urls).setUsername(s.optString("username")).setPassword(s.optString("credential")).createIceServer()
            }
        }
        val config = PeerConnection.RTCConfiguration(servers).apply { sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN }
        val pc = f.createPeerConnection(config, this) ?: return
        this.pc = pc
        val track = f.createAudioTrack("audio0", f.createAudioSource(MediaConstraints()))
        this.track = track
        pc.addTrack(track, listOf("stream0"))
        stop = link.subscribe(WATCH, JSONObject().put("c", callId)) { d ->
            val s = d.optJSONObject("callSignals") ?: return@subscribe
            handle(s.optString("kind"), s.optString("data"))
        }
        if (!offerer) return
        val constraints = MediaConstraints().apply { mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveAudio", "true")) }
        pc.createOffer(object : Sdp() {
            override fun onCreateSuccess(sdp: SessionDescription) {
                pc.setLocalDescription(object : Sdp() {
                    override fun onSetSuccess() { signal("offer", JSONObject().put("type", "offer").put("sdp", sdp.description)) }
                }, sdp)
            }
        }, constraints)
    }

    private fun handle(kind: String, data: String) {
        val pc = pc ?: return
        val m = runCatching { JSONObject(data) }.getOrNull() ?: return
        when (kind) {
            "offer" -> pc.setRemoteDescription(object : Sdp() {
                override fun onSetSuccess() {
                    pc.createAnswer(object : Sdp() {
                        override fun onCreateSuccess(sdp: SessionDescription) {
                            pc.setLocalDescription(object : Sdp() {
                                override fun onSetSuccess() {
                                    signal("answer", JSONObject().put("type", "answer").put("sdp", sdp.description))
                                    flush()
                                }
                            }, sdp)
                        }
                    }, MediaConstraints())
                }
            }, SessionDescription(SessionDescription.Type.OFFER, m.optString("sdp")))
            "answer" -> pc.setRemoteDescription(object : Sdp() {
                override fun onSetSuccess() { flush() }
            }, SessionDescription(SessionDescription.Type.ANSWER, m.optString("sdp")))
            "candidate" -> {
                val c = IceCandidate(m.optString("sdpMid"), m.optInt("sdpMLineIndex"), m.optString("candidate"))
                synchronized(pending) { if (pc.remoteDescription == null) pending += c else pc.addIceCandidate(c) }
            }
            "hand" -> onTeamHand?.invoke(m.optBoolean("on", false))
            "hangup" -> hangUp(remote = true)
        }
    }

    private fun flush() = synchronized(pending) {
        pending.forEach { pc?.addIceCandidate(it) }
        pending.clear()
    }

    /** Mutes or unmutes the microphone. */
    /** Raises or lowers this side's hand so the team sees it. */
    fun raiseHand(up: Boolean) = signal("hand", JSONObject().put("on", up))

    fun mute(muted: Boolean) { track?.setEnabled(!muted) }

    /** Ends the call for both sides. Call it off the main thread. */
    @Synchronized fun hangUp(remote: Boolean = false) {
        if (ended) return
        ended = true
        if (!remote) signal("hangup", JSONObject())
        stop?.invoke()
        pc?.close()
        pc = null
        engage.endSupportCall(callId)
        onEnd?.invoke()
    }

    override fun onIceCandidate(candidate: IceCandidate) {
        signal("candidate", JSONObject().put("candidate", candidate.sdp).put("sdpMid", candidate.sdpMid).put("sdpMLineIndex", candidate.sdpMLineIndex))
    }
    override fun onIceConnectionChange(state: PeerConnection.IceConnectionState) {
        if (state == PeerConnection.IceConnectionState.FAILED) Thread { hangUp(remote = true) }.start()
    }
    override fun onSignalingChange(state: PeerConnection.SignalingState) {}
    override fun onIceConnectionReceivingChange(receiving: Boolean) {}
    override fun onIceGatheringChange(state: PeerConnection.IceGatheringState) {}
    override fun onIceCandidatesRemoved(candidates: Array<out IceCandidate>) {}
    override fun onAddStream(stream: MediaStream) {}
    override fun onRemoveStream(stream: MediaStream) {}
    override fun onDataChannel(channel: DataChannel) {}
    override fun onRenegotiationNeeded() {}
    override fun onAddTrack(receiver: RtpReceiver, streams: Array<out MediaStream>) {}
}
