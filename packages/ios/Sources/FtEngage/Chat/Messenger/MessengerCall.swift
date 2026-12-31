import Combine
import Foundation

/// The voice side of one call. `FtEngageCalls` has one made from WebRTC: `EngageCallAudio`.
@MainActor
public protocol CallAudio: AnyObject {
    /// Set by the messenger: true once voice flows, false when it drops.
    var onConnected: ((Bool) -> Void)? { get set }
    func start(_ iceServers: [[String: Any]], offerer: Bool) async throws
    func handle(_ kind: String, _ data: String)
    func mute(_ muted: Bool)
    func speaker(_ on: Bool)
    func close()
}

public typealias CallAudioFactory = @MainActor (_ signal: @escaping @Sendable (_ kind: String, _ data: String) -> Void) -> CallAudio

public enum CallPhase: Sendable { case ringing, connecting, connected, ended, refused }

/// One voice call on the chat session: rings or answers, carries signals, and tells the server when it ends.
@MainActor
public final class MessengerCall: ObservableObject {
    @Published public private(set) var phase: CallPhase
    @Published public private(set) var muted = false
    @Published public private(set) var speaker = false
    public private(set) var refusal: String?
    public private(set) var connectedAt: Date?
    public private(set) var callId: String?
    public let name: String
    private let data: MessengerData
    private let factory: CallAudioFactory
    private var audio: CallAudio?
    private var stopSignals: (() -> Void)?

    private nonisolated static let send = "mutation ($c: ID!, $k: String!, $d: String!) { sendCallSignal(callId: $c, kind: $k, data: $d) }"
    private nonisolated static let watch = "subscription ($c: ID!) { callSignals(callId: $c) { kind data } }"

    public init(data: MessengerData, name: String, ringingId: String? = nil, factory: @escaping CallAudioFactory) {
        self.data = data
        self.name = name
        self.factory = factory
        callId = ringingId
        phase = ringingId == nil ? .connecting : .ringing
    }

    private func to(_ next: CallPhase) {
        if phase != .ended { phase = next }
    }

    private func action(_ id: String, _ action: String) async throws -> [String: Any] {
        let safe = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? id
        let out = try await data.chat.api.post("/v1/chat/calls/\(safe)/\(action)", [:])
        return (try? JSONSerialization.jsonObject(with: out)) as? [String: Any] ?? [:]
    }

    private func answered(_ id: String) async throws -> [String: Any] {
        var attempt = 0
        while true {
            do {
                return try await action(id, "answer")
            } catch ChatError.problem(_, "not_ready") where attempt <= 7 {
                attempt += 1
                try await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    private func open(_ place: () async throws -> ([String: Any], Bool)) async {
        do {
            let (answer, offerer) = try await place()
            guard let id = callId, let link = data.link else { throw ChatError.problem(0, "unavailable") }
            let audio = factory { kind, payload in link.send(Self.send, ["c": id, "k": kind, "d": payload]) }
            self.audio = audio
            audio.onConnected = { [weak self] on in
                guard let self else { return }
                if on, self.connectedAt == nil { self.connectedAt = Date() }
                self.to(on ? .connected : .connecting)
            }
            stopSignals = link.subscribe(Self.watch, ["c": id]) { [weak self] d in
                guard let s = d["callSignals"] as? [String: Any], let kind = s["kind"] as? String else { return }
                let payload = s["data"] as? String ?? ""
                Task { @MainActor in
                    if kind == "hangup" { await self?.end(remote: true) } else { self?.audio?.handle(kind, payload) }
                }
            }
            try await audio.start(answer["iceServers"] as? [[String: Any]] ?? [], offerer: offerer)
        } catch {
            if case .problem(_, let code) = error as? ChatError { refusal = code } else { refusal = "unavailable" }
            to(.refused)
            release()
        }
    }

    public func start(_ conversationId: String) async {
        await open {
            let out = try await data.chat.api.post("/v1/chat/calls", ["conversationId": conversationId])
            let made = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any] ?? [:]
            guard let id = (made["call"] as? [String: Any])?["id"] as? String else { throw ChatError.problem(500, "unavailable") }
            callId = id
            if made["merged"] as? Bool == true { return (try await answered(id), true) }
            return (made, false)
        }
    }

    public func answer() async {
        guard let id = callId else { return }
        to(.connecting)
        await open { (try await answered(id), true) }
    }

    public func mute(_ on: Bool) {
        muted = on
        audio?.mute(on)
    }

    public func speaker(_ on: Bool) {
        speaker = on
        audio?.speaker(on)
    }

    private func release() {
        stopSignals?()
        stopSignals = nil
        audio?.close()
        audio = nil
    }

    public func end(remote: Bool = false, action how: String = "end") async {
        guard phase != .ended, phase != .refused else { return }
        phase = .ended
        if !remote, let id = callId { data.link?.send(Self.send, ["c": id, "k": "hangup", "d": "{}"]) }
        release()
        if let id = callId { _ = try? await action(id, how) }
    }
}

/// What to say when a call cannot be placed.
public func refusalText(_ code: String?) -> String {
    switch code {
    case "no_agent", "take_the_chat_first": return "No one is on your chat yet. Send a message and call once a person joins."
    case "minutes_used", "call_minutes_used": return "Calls are not available right now. Please send a message."
    case "recording_unavailable": return "Calls cannot be recorded right now, so they are off."
    case "calls_off", "customer_calls_off": return "Calls are turned off. Please send a message."
    case "rate_limited": return "Too many calls. Please wait a minute."
    default: return "The call could not be connected. Please try again."
    }
}
