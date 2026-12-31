package io.ftengage.calls

import android.content.Context
import android.media.AudioManager
import io.ftengage.chat.messenger.CallAudio
import io.ftengage.chat.messenger.CallAudioFactory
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

/** Voice for the messenger's calls: `EngageMessengerOptions(calls = EngageCallAudio)`. Needs `ftengage-chat`. */
object EngageCallAudio : CallAudioFactory {
    override fun create(context: Context, signal: (kind: String, data: String) -> Unit): CallAudio = WebRtcAudio(context.applicationContext, signal)
}

private class WebRtcAudio(private val context: Context, private val signal: (String, String) -> Unit) : CallAudio, PeerConnection.Observer {
    override var onConnected: ((Boolean) -> Unit)? = null
    private var factory: PeerConnectionFactory? = null
    private var pc: PeerConnection? = null
    private var track: AudioTrack? = null
    private val pending = mutableListOf<IceCandidate>()
    private val early = mutableListOf<Pair<String, String>>()
    private var muted = false
    private var closed = false
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var mode = AudioManager.MODE_NORMAL

    private open class Sdp : SdpObserver {
        override fun onCreateSuccess(sdp: SessionDescription) {}
        override fun onSetSuccess() {}
        override fun onCreateFailure(error: String?) {}
        override fun onSetFailure(error: String?) {}
    }

    override fun start(iceServers: JSONArray, offerer: Boolean) {
        if (closed) return
        PeerConnectionFactory.initialize(PeerConnectionFactory.InitializationOptions.builder(context).createInitializationOptions())
        val f = PeerConnectionFactory.builder().createPeerConnectionFactory().also { factory = it }
        val servers = List(iceServers.length()) { i ->
            val s = iceServers.getJSONObject(i)
            val urls = s.optJSONArray("urls")?.let { u -> List(u.length()) { u.getString(it) } } ?: listOf(s.optString("urls"))
            PeerConnection.IceServer.builder(urls).setUsername(s.optString("username")).setPassword(s.optString("credential")).createIceServer()
        }
        val config = PeerConnection.RTCConfiguration(servers).apply { sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN }
        val pc = f.createPeerConnection(config, this) ?: error("no peer connection")
        this.pc = pc
        mode = audio.mode
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        val t = f.createAudioTrack("audio0", f.createAudioSource(MediaConstraints()))
        t.setEnabled(!muted)
        track = t
        pc.addTrack(t, listOf("stream0"))
        if (offerer) pc.createOffer(object : Sdp() {
            override fun onCreateSuccess(sdp: SessionDescription) {
                pc.setLocalDescription(object : Sdp() {
                    override fun onSetSuccess() = signal("offer", JSONObject().put("type", "offer").put("sdp", sdp.description).toString())
                }, sdp)
            }
        }, MediaConstraints().apply { mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveAudio", "true")) })
        val queued = early.toList()
        early.clear()
        queued.forEach { handle(it.first, it.second) }
    }

    override fun handle(kind: String, data: String) {
        if (closed) return
        val pc = pc ?: run { early += kind to data; return }
        val m = runCatching { JSONObject(data) }.getOrNull() ?: return
        when (kind) {
            "offer" -> pc.setRemoteDescription(object : Sdp() {
                override fun onSetSuccess() {
                    flush()
                    pc.createAnswer(object : Sdp() {
                        override fun onCreateSuccess(sdp: SessionDescription) {
                            pc.setLocalDescription(object : Sdp() {
                                override fun onSetSuccess() = signal("answer", JSONObject().put("type", "answer").put("sdp", sdp.description).toString())
                            }, sdp)
                        }
                    }, MediaConstraints())
                }
            }, SessionDescription(SessionDescription.Type.OFFER, m.optString("sdp")))
            "answer" -> pc.setRemoteDescription(object : Sdp() {
                override fun onSetSuccess() = flush()
            }, SessionDescription(SessionDescription.Type.ANSWER, m.optString("sdp")))
            "candidate" -> {
                val c = IceCandidate(m.optString("sdpMid"), m.optInt("sdpMLineIndex"), m.optString("candidate"))
                synchronized(pending) { if (pc.remoteDescription == null) pending += c else pc.addIceCandidate(c) }
            }
        }
    }

    private fun flush() = synchronized(pending) {
        pending.forEach { pc?.addIceCandidate(it) }
        pending.clear()
    }

    override fun mute(muted: Boolean) {
        this.muted = muted
        track?.setEnabled(!muted)
    }

    @Suppress("DEPRECATION")
    override fun speaker(on: Boolean) {
        audio.isSpeakerphoneOn = on
    }

    @Suppress("DEPRECATION")
    override fun close() {
        if (closed) return
        closed = true
        if (pc != null) {
            audio.isSpeakerphoneOn = false
            audio.mode = mode
        }
        pc?.dispose()
        pc = null
        factory?.dispose()
        factory = null
    }

    override fun onIceCandidate(candidate: IceCandidate) =
        signal("candidate", JSONObject().put("candidate", candidate.sdp).put("sdpMid", candidate.sdpMid).put("sdpMLineIndex", candidate.sdpMLineIndex).toString())
    override fun onConnectionChange(newState: PeerConnection.PeerConnectionState) {
        when (newState) {
            PeerConnection.PeerConnectionState.CONNECTED -> main.post { onConnected?.invoke(true) }
            PeerConnection.PeerConnectionState.DISCONNECTED, PeerConnection.PeerConnectionState.FAILED -> main.post { onConnected?.invoke(false) }
            else -> Unit
        }
    }
    override fun onIceConnectionChange(state: PeerConnection.IceConnectionState) {}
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
