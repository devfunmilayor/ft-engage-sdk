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
        var h = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)"]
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
    /// agent on the chat yet. Audio needs the FtEngageCalls library.
    public func startSupportCall() async -> (String, [[String: Any]])? {
        guard let ex = transport as? EngageExchanger, let url = supportURL("/v1/support/chat/call"),
              let body = try? JSONSerialization.data(withJSONObject: ["installId": installId]),
              let (status, data) = try? await ex.exchange(url, headers: supportHeaders, body: body), status == 201,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = (json["call"] as? [String: Any])?["id"] as? String else { return nil }
        return (id, json["iceServers"] as? [[String: Any]] ?? [])
    }

    /// Answers the agent's ringing call; returns the ICE servers, or nil.
    public func answerSupportCall(_ callId: String) async -> [[String: Any]]? {
        guard let ex = transport as? EngageExchanger, let url = supportURL("/v1/support/chat/call/\(callId)/answer"),
              let body = try? JSONSerialization.data(withJSONObject: ["installId": installId]),
              let (status, data) = try? await ex.exchange(url, headers: supportHeaders, body: body), status == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["iceServers"] as? [[String: Any]] ?? []
    }

    /// Ends a call, so its minutes are counted.
    public func endSupportCall(_ callId: String) async {
        guard let url = supportURL("/v1/support/chat/call/\(callId)/end"), let body = try? JSONSerialization.data(withJSONObject: ["installId": installId]) else { return }
        _ = try? await transport.post(url, headers: supportHeaders, body: body)
    }

    /// The chat, pushed live while iterated (open it while the chat screen shows). Ends at once without liveEndpoint.
    public func watchSupportChat() -> AsyncStream<SupportChat?> {
        guard let live = config.liveEndpoint else { return AsyncStream { $0.finish() } }
        return LiveChatSocket.stream(url: live, publicKey: config.publicKey, installId: installId)
    }
}

/// graphql-ws over URLSessionWebSocketTask, subscribed to this device's chat only.
enum LiveChatSocket {
    static let query = "subscription { myChat { id status messages { id author body at } call { id status startedBy } } }"

    static func stream(url: URL, publicKey: String, installId: String) -> AsyncStream<SupportChat?> {
        AsyncStream { continuation in
            var request = URLRequest(url: url)
            request.setValue("graphql-transport-ws", forHTTPHeaderField: "Sec-WebSocket-Protocol")
            let task = URLSession.shared.webSocketTask(with: request)
            func send(_ object: [String: Any]) {
                guard let data = try? JSONSerialization.data(withJSONObject: object), let text = String(data: data, encoding: .utf8) else { return }
                task.send(.string(text)) { _ in }
            }
            func receive() {
                task.receive { result in
                    guard case .success(let message) = result, case .string(let text) = message,
                          let m = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                        continuation.finish()
                        return
                    }
                    switch m["type"] as? String {
                    case "connection_ack": send(["id": "1", "type": "subscribe", "payload": ["query": query]])
                    case "ping": send(["type": "pong"])
                    case "next":
                        let data = (m["payload"] as? [String: Any])?["data"] as? [String: Any]
                        continuation.yield(SupportChat.live(data?["myChat"]))
                    default: break
                    }
                    receive()
                }
            }
            task.resume()
            send(["type": "connection_init", "payload": ["authorization": "Bearer \(publicKey)", "installId": installId]])
            receive()
            continuation.onTermination = { _ in task.cancel(with: .normalClosure, reason: nil) }
        }
    }
}
