import FtEngage
import Foundation
import WebRTC
#if os(iOS)
import AVFoundation
#endif

/// Voice for the messenger's calls: `EngageMessengerOptions(calls: engageCallAudio)`. Add NSMicrophoneUsageDescription
/// to your Info.plist.
@MainActor
public func engageCallAudio(_ signal: @escaping @Sendable (_ kind: String, _ data: String) -> Void) -> CallAudio { WebRtcCallAudio(signal) }

@MainActor
private final class WebRtcCallAudio: CallAudio {
    var onConnected: ((Bool) -> Void)?
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()
    private let signal: @Sendable (String, String) -> Void
    private var pc: RTCPeerConnection?
    private var track: RTCAudioTrack?
    private var observer: Observer?
    private var pending: [RTCIceCandidate] = []
    private var early: [(String, String)] = []
    private var muted = false
    private var closed = false

    init(_ signal: @escaping @Sendable (String, String) -> Void) { self.signal = signal }

    private final class Observer: NSObject, RTCPeerConnectionDelegate, @unchecked Sendable {
        let signal: @Sendable (String, String) -> Void
        let connected: @Sendable (Bool) -> Void
        init(signal: @escaping @Sendable (String, String) -> Void, connected: @escaping @Sendable (Bool) -> Void) {
            self.signal = signal
            self.connected = connected
        }
        func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
            signal("candidate", json(["candidate": candidate.sdp, "sdpMid": candidate.sdpMid ?? "", "sdpMLineIndex": Int(candidate.sdpMLineIndex)]))
        }
        func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
            if newState == .connected || newState == .completed { connected(true) }
            if newState == .failed || newState == .disconnected { connected(false) }
        }
        func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
        func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
        func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
        func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
        func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
        func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
        func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
    }

    func start(_ iceServers: [[String: Any]], offerer: Bool) async throws {
        guard !closed else { return }
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.iceServers = iceServers.map { s in
            RTCIceServer(urlStrings: s["urls"] as? [String] ?? (s["urls"] as? String).map { [$0] } ?? [], username: s["username"] as? String, credential: s["credential"] as? String)
        }
        let none = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let observer = Observer(signal: signal) { [weak self] on in Task { @MainActor in self?.onConnected?(on) } }
        self.observer = observer
        guard let pc = Self.factory.peerConnection(with: config, constraints: none, delegate: observer) else { throw ChatError.problem(0, "unavailable") }
        self.pc = pc
        let track = Self.factory.audioTrack(with: Self.factory.audioSource(with: none), trackId: "audio0")
        track.isEnabled = !muted
        self.track = track
        pc.add(track, streamIds: ["stream0"])
        if offerer {
            let signal = signal
            pc.offer(for: RTCMediaConstraints(mandatoryConstraints: ["OfferToReceiveAudio": "true"], optionalConstraints: nil)) { sdp, _ in
                guard let sdp else { return }
                pc.setLocalDescription(sdp) { _ in signal("offer", json(["type": "offer", "sdp": sdp.sdp])) }
            }
        }
        let queued = early
        early = []
        for (kind, data) in queued { handle(kind, data) }
    }

    func handle(_ kind: String, _ data: String) {
        guard !closed else { return }
        guard let pc else { early.append((kind, data)); return }
        guard let m = (try? JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any] else { return }
        let sdp = m["sdp"] as? String ?? ""
        switch kind {
        case "offer":
            let signal = signal
            pc.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: sdp)) { [weak self] _ in
                Task { @MainActor in self?.flush() }
                pc.answer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)) { answer, _ in
                    guard let answer else { return }
                    pc.setLocalDescription(answer) { _ in signal("answer", json(["type": "answer", "sdp": answer.sdp])) }
                }
            }
        case "answer":
            pc.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp)) { [weak self] _ in Task { @MainActor in self?.flush() } }
        case "candidate":
            let c = RTCIceCandidate(sdp: m["candidate"] as? String ?? "", sdpMLineIndex: Int32(m["sdpMLineIndex"] as? Int ?? 0), sdpMid: m["sdpMid"] as? String)
            if pc.remoteDescription == nil { pending.append(c) } else { pc.add(c) { _ in } }
        default:
            break
        }
    }

    private func flush() {
        for c in pending { pc?.add(c) { _ in } }
        pending = []
    }

    func mute(_ muted: Bool) {
        self.muted = muted
        track?.isEnabled = !muted
    }

    func speaker(_ on: Bool) {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().overrideOutputAudioPort(on ? .speaker : .none)
        #endif
    }

    func close() {
        closed = true
        pc?.close()
        pc = nil
        track = nil
        observer = nil
    }
}

private func json(_ o: [String: Any]) -> String {
    (try? JSONSerialization.data(withJSONObject: o)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
}
