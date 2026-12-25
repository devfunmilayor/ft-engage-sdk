import Foundation
import FtEngage
import WebRTC

/// A voice call with the app's team on the customer's chat, peer to peer over WebRTC. Start one with
/// `SupportCall.call(engage)`, or answer the agent's ringing call (`chat.call` in the live chat) with `answer`.
/// Add NSMicrophoneUsageDescription to your Info.plist.
public final class SupportCall: NSObject, RTCPeerConnectionDelegate, @unchecked Sendable {
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()
    private static let send = "mutation ($c: ID!, $k: String!, $d: String!) { sendCallSignal(callId: $c, kind: $k, data: $d) }"
    private static let watch = "subscription ($c: ID!) { callSignals(callId: $c) { kind data } }"

    public let callId: String
    private let engage: FtEngage
    private let link: LiveLink
    private var pc: RTCPeerConnection?
    private var track: RTCAudioTrack?
    private var stop: (() -> Void)?
    private var pending: [RTCIceCandidate] = []
    private var ended = false
    /// Called once when the call ends, from either side.
    public var onEnd: (() -> Void)?
    /// Called when the team raises (true) or lowers (false) a hand on the call.
    public var onTeamHand: ((Bool) -> Void)?

    private init(engage: FtEngage, link: LiveLink, callId: String) {
        self.engage = engage
        self.link = link
        self.callId = callId
    }

    private static func link(_ engage: FtEngage) async -> LiveLink? {
        let config = await engage.config
        guard let live = config.liveEndpoint else { return nil }
        return LiveLink(url: live, publicKey: config.publicKey, installId: await engage.installId, deviceSecret: await engage.deviceSecret)
    }

    /// Calls the team. Nil without liveEndpoint or when the chat has no agent yet.
    public static func call(_ engage: FtEngage) async -> SupportCall? {
        guard let link = await link(engage), let placed = await engage.placeSupportCall() else { return nil }
        if placed.merged { return await answer(engage, callId: placed.callId) }
        let c = SupportCall(engage: engage, link: link, callId: placed.callId)
        c.start(placed.iceServers, offerer: false)
        return c
    }

    /// Answers the agent's ringing call.
    public static func answer(_ engage: FtEngage, callId: String) async -> SupportCall? {
        guard let link = await link(engage), let ice = await engage.answerSupportCall(callId) else { return nil }
        let c = SupportCall(engage: engage, link: link, callId: callId)
        c.start(ice, offerer: true)
        return c
    }

    private func signal(_ kind: String, _ data: [String: Any]) {
        guard let json = try? JSONSerialization.data(withJSONObject: data), let text = String(data: json, encoding: .utf8) else { return }
        link.send(Self.send, ["c": callId, "k": kind, "d": text])
    }

    private func start(_ iceServers: [[String: Any]], offerer: Bool) {
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.iceServers = iceServers.map { s in
            RTCIceServer(urlStrings: s["urls"] as? [String] ?? [], username: s["username"] as? String, credential: s["credential"] as? String)
        }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: self) else { return }
        self.pc = pc
        let track = Self.factory.audioTrack(with: Self.factory.audioSource(with: constraints), trackId: "audio0")
        self.track = track
        pc.add(track, streamIds: ["stream0"])
        stop = link.subscribe(Self.watch, ["c": callId]) { [weak self] d in
            guard let s = d["callSignals"] as? [String: Any], let kind = s["kind"] as? String, let data = s["data"] as? String else { return }
            self?.handle(kind, data)
        }
        guard offerer else { return }
        let offerConstraints = RTCMediaConstraints(mandatoryConstraints: ["OfferToReceiveAudio": "true"], optionalConstraints: nil)
        pc.offer(for: offerConstraints) { [weak self] sdp, _ in
            guard let self, let sdp else { return }
            pc.setLocalDescription(sdp) { _ in self.signal("offer", ["type": "offer", "sdp": sdp.sdp]) }
        }
    }

    private func handle(_ kind: String, _ data: String) {
        guard let pc, let m = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any] else { return }
        switch kind {
        case "offer":
            pc.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: m["sdp"] as? String ?? "")) { [weak self] _ in
                guard let self else { return }
                pc.answer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)) { sdp, _ in
                    guard let sdp else { return }
                    pc.setLocalDescription(sdp) { _ in self.signal("answer", ["type": "answer", "sdp": sdp.sdp]) }
                    self.flush()
                }
            }
        case "answer":
            pc.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: m["sdp"] as? String ?? "")) { [weak self] _ in self?.flush() }
        case "candidate":
            let c = RTCIceCandidate(sdp: m["candidate"] as? String ?? "", sdpMLineIndex: Int32(m["sdpMLineIndex"] as? Int ?? 0), sdpMid: m["sdpMid"] as? String)
            if pc.remoteDescription == nil { pending.append(c) } else { pc.add(c) { _ in } }
        case "hand":
            onTeamHand?(m["on"] as? Bool == true)
        case "hangup":
            hangUp(remote: true)
        default: break
        }
    }

    private func flush() {
        for c in pending { pc?.add(c) { _ in } }
        pending = []
    }

    /// Raises or lowers this side's hand so the team sees it.
    public func raiseHand(_ up: Bool) { signal("hand", ["on": up]) }

    /// Mutes or unmutes the microphone.
    public func mute(_ muted: Bool) { track?.isEnabled = !muted }

    /// Ends the call for both sides.
    public func hangUp(remote: Bool = false) {
        guard !ended else { return }
        ended = true
        if !remote { signal("hangup", [:]) }
        stop?()
        pc?.close()
        pc = nil
        let engage = engage, id = callId
        Task { await engage.endSupportCall(id) }
        onEnd?()
    }

    public func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        signal("candidate", ["candidate": candidate.sdp, "sdpMid": candidate.sdpMid ?? "", "sdpMLineIndex": Int(candidate.sdpMLineIndex)])
    }
    public func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    public func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    public func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    public func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    public func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        if newState == .failed || newState == .closed { hangUp(remote: true) }
    }
    public func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    public func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    public func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}
