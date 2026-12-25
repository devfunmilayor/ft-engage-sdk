import Foundation

/// One line in a support chat. `author` is customer, bot (the AI agent), agent (a person) or system.
public struct SupportChatMessage: Sendable, Equatable, Identifiable {
    public let id: String
    public let author: String
    public let body: String
    public let at: Date
    public var mine: Bool { author == "customer" }
}

/// A ringing or active voice call on the chat.
public struct SupportCallInfo: Sendable, Equatable {
    public let id: String
    public let status: String
    public let startedBy: String
}

/// The customer's chat with the app's team. `status` is none before the first message.
public struct SupportChat: Sendable, Equatable {
    public let id: String?
    public let status: String
    public var messages: [SupportChatMessage]
    public var call: SupportCallInfo?
    public var withPerson: Bool { status == "assigned" }
    public var waitingForPerson: Bool { status == "queued" }

    static func messages(_ raw: Any?) -> [SupportChatMessage] {
        (raw as? [[String: Any]] ?? []).compactMap { m in
            guard let id = m["id"] as? String, let author = m["author"] as? String, let body = m["body"] as? String,
                  ["customer", "bot", "agent", "system"].contains(author),
                  let at = (m["at"] as? String).flatMap({ ISO8601DateFormatter.engage.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) })
            else { return nil }
            return SupportChatMessage(id: id, author: author, body: body, at: at)
        }
    }

    static func call(_ raw: Any?) -> SupportCallInfo? {
        guard let c = raw as? [String: Any], let id = c["id"] as? String, let status = c["status"] as? String, let by = c["startedBy"] as? String else { return nil }
        return SupportCallInfo(id: id, status: status, startedBy: by)
    }

    /// Reads GET or POST /v1/support/chat, adding new lines after the ones already shown.
    public static func parse(_ data: Data, before: [SupportChatMessage] = []) -> SupportChat? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let c = json["conversation"] as? [String: Any]
        let seen = Set(before.map(\.id))
        return SupportChat(id: c?["id"] as? String, status: c?["status"] as? String ?? "none", messages: before + messages(json["messages"]).filter { !seen.contains($0.id) }, call: nil)
    }

    /// Reads a `myChat` push from the live socket.
    static func live(_ raw: Any?) -> SupportChat? {
        guard let c = raw as? [String: Any] else { return nil }
        return SupportChat(id: c["id"] as? String, status: c["status"] as? String ?? "none", messages: messages(c["messages"]), call: call(c["call"]))
    }
}

/// What happened when the customer asked for a person.
public enum Handoff: Sendable { case connecting, teamUnavailable, failed }

extension FtEngage {
    private func supportURL(_ path: String) -> URL? {
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + path)
    }

    private var supportHeaders: [String: String] {
        var h = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        h["x-engage-app"] = config.appId
        return h
    }

    /// The customer's support chat so far, or nil when it cannot be read.
    public func supportChat() async -> SupportChat? {
        guard let reader = transport as? EngageReader, let url = supportURL("/v1/support/chat?installId=" + installId),
              let (status, data) = try? await reader.get(url, headers: supportHeaders), status == 200 else { return nil }
        return SupportChat.parse(data)
    }

    /// Sends a message to the app's team. The AI agent may answer at once; its reply is in the result.
    public func sendSupportMessage(_ body: String, name: String? = nil, email: String? = nil, current: SupportChat? = nil) async -> SupportChat? {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 4000, let ex = transport as? EngageExchanger, let url = supportURL("/v1/support/chat") else { return nil }
        var payload: [String: Any] = ["installId": installId, "body": text]
        payload["name"] = name
        payload["email"] = email
        guard let json = try? JSONSerialization.data(withJSONObject: payload),
              let (status, data) = try? await ex.exchange(url, headers: supportHeaders, body: json), status == 200 else { return nil }
        return SupportChat.parse(data, before: current?.messages ?? [])
    }

    /// "Talk to a person": hands the chat from the AI agent to the team.
    public func talkToPerson() async -> Handoff {
        guard let url = supportURL("/v1/support/chat/handoff"), let json = try? JSONSerialization.data(withJSONObject: ["installId": installId]),
              let status = try? await transport.post(url, headers: supportHeaders, body: json) else { return .failed }
        return status == 200 ? .connecting : status == 402 ? .teamUnavailable : .failed
    }

    /// Starts a voice call with the team on the customer's chat: the call id and ICE servers, or nil when there is no
    /// agent on the chat yet. Audio needs the FtEngageCalls library. Returns nil too when the team was already calling
    /// and this press picked their call up; use `placeSupportCall()` to tell the two apart.
    public func startSupportCall() async -> (String, [[String: Any]])? {
        guard let placed = await placeSupportCall(), !placed.merged else { return nil }
        return (placed.callId, placed.iceServers)
    }

    /// Places a call to the team. `merged` is true when the team was already ringing this chat, so pressing call picked
    /// that call up: answer it with `answerSupportCall` instead of waiting for an offer. Nil when no call could start,
    /// for example no agent on the chat yet or a call already under way.
    public func placeSupportCall() async -> (callId: String, iceServers: [[String: Any]], merged: Bool)? {
        guard let ex = transport as? EngageExchanger, let url = supportURL("/v1/support/chat/call"),
              let body = try? JSONSerialization.data(withJSONObject: ["installId": installId]),
              let (status, data) = try? await ex.exchange(url, headers: supportHeaders, body: body), status == 201 || status == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = (json["call"] as? [String: Any])?["id"] as? String else { return nil }
        return (id, json["iceServers"] as? [[String: Any]] ?? [], json["merged"] as? Bool ?? false)
    }

    /// Answers the agent's ringing call; returns the ICE servers, or nil. The team sets up the recording before a call can
    /// be answered, so a call answered in the first moments is retried briefly.
    public func answerSupportCall(_ callId: String) async -> [[String: Any]]? {
        guard let ex = transport as? EngageExchanger, let url = supportURL("/v1/support/chat/call/\(callId)/answer"),
              let body = try? JSONSerialization.data(withJSONObject: ["installId": installId]) else { return nil }
        for _ in 0..<8 {
            guard let (status, data) = try? await ex.exchange(url, headers: supportHeaders, body: body) else { return nil }
            if status == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return json["iceServers"] as? [[String: Any]] ?? []
            }
            guard status == 409, String(data: data, encoding: .utf8)?.contains("recording_required") == true else { return nil }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return nil
    }

    /// Ends a call, so its minutes are counted.
    public func endSupportCall(_ callId: String) async {
        guard let url = supportURL("/v1/support/chat/call/\(callId)/end"), let body = try? JSONSerialization.data(withJSONObject: ["installId": installId]) else { return }
        _ = try? await transport.post(url, headers: supportHeaders, body: body)
    }

    /// The chat, pushed live while iterated (open it while the chat screen shows). Ends at once without liveEndpoint.
    public func watchSupportChat() -> AsyncStream<SupportChat?> {
        guard let live = config.liveEndpoint else { return AsyncStream { $0.finish() } }
        return LiveChatSocket.stream(url: live, publicKey: config.publicKey, installId: installId, seal: config.seal, deviceSecret: deviceSecret)
    }
}

/// graphql-ws over URLSessionWebSocketTask, subscribed to this device's chat only. If the socket drops it is opened
/// again after a growing wait, so a call from the team still reaches the device after a network change.
enum LiveChatSocket {
    static let query = "subscription { myChat { id status messages { id author body at } call { id status startedBy } } }"

    static func stream(url: URL, publicKey: String, installId: String, seal: SealPolicy = SealPolicy(), deviceSecret: String? = nil) -> AsyncStream<SupportChat?> {
        AsyncStream { continuation in
            let state = LiveState()
            func open() {
                if state.stopped { return }
                var request = URLRequest(url: url)
                request.setValue("graphql-transport-ws", forHTTPHeaderField: "Sec-WebSocket-Protocol")
                let task = liveSocketTask(request, seal: seal)
                state.generation += 1
                let mine = state.generation
                state.task = task
                func send(_ object: [String: Any]) {
                    guard let data = try? JSONSerialization.data(withJSONObject: object), let text = String(data: data, encoding: .utf8) else { return }
                    task.send(.string(text)) { _ in }
                }
                func lost() {
                    if state.stopped || state.generation != mine { return }
                    state.failures += 1
                    let wait = UInt64(1_000_000_000) << UInt64(min(state.failures - 1, 5))
                    Task {
                        try? await Task.sleep(nanoseconds: wait)
                        open()
                    }
                }
                func receive() {
                    task.receive { result in
                        guard case .success(let message) = result, case .string(let text) = message,
                              let m = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                            lost()
                            return
                        }
                        switch m["type"] as? String {
                        case "connection_ack": send(["id": "1", "type": "subscribe", "payload": ["query": query]])
                        case "ping": send(["type": "pong"])
                        case "next":
                            state.failures = 0
                            let data = (m["payload"] as? [String: Any])?["data"] as? [String: Any]
                            continuation.yield(SupportChat.live(data?["myChat"]))
                        default: break
                        }
                        receive()
                    }
                }
                task.resume()
                var signIn: [String: Any] = ["authorization": "Bearer \(publicKey)", "installId": installId]
                signIn["deviceSecret"] = deviceSecret
                send(["type": "connection_init", "payload": signIn])
                receive()
            }
            open()
            continuation.onTermination = { _ in
                state.stopped = true
                state.task?.cancel(with: .normalClosure, reason: nil)
            }
        }
    }
}

private final class LiveState: @unchecked Sendable {
    var stopped = false
    var failures = 0
    var generation = 0
    var task: (any SocketTask)?
}
