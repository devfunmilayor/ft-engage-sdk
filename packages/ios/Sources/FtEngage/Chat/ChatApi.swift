import Foundation

/// How chat talks to the network; replace it in tests.
public protocol ChatHttp: Sendable {
    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data)
    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int
    /// Like `put`, telling how many bytes have gone. Called from any thread.
    func put(_ url: URL, headers: [String: String], body: Data, onSent: @escaping @Sendable (Int) -> Void) async throws -> Int
}

public extension ChatHttp {
    func put(_ url: URL, headers: [String: String], body: Data, onSent: @escaping @Sendable (Int) -> Void) async throws -> Int {
        try await put(url, headers: headers, body: body)
    }
}

private final class SentCounter: NSObject, URLSessionTaskDelegate, Sendable {
    let onSent: @Sendable (Int) -> Void
    init(_ onSent: @escaping @Sendable (Int) -> Void) { self.onSent = onSent }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        onSent(Int(totalBytesSent))
    }
}

public struct URLSessionChatHttp: ChatHttp {
    public init() {}

    public func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = method
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        r.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: r)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    public func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        let (_, response) = try await URLSession.shared.upload(for: Self.upload(url, headers), from: body)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    public func put(_ url: URL, headers: [String: String], body: Data, onSent: @escaping @Sendable (Int) -> Void) async throws -> Int {
        guard #available(iOS 15.0, *) else { return try await put(url, headers: headers, body: body) }
        let (_, response) = try await URLSession.shared.upload(for: Self.upload(url, headers), from: body, delegate: SentCounter(onSent))
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    private static func upload(_ url: URL, _ headers: [String: String]) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 120)
        r.httpMethod = "PUT"
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        return r
    }
}

public enum ChatError: Error, Equatable {
    /// The trial ended unpaid (`paused`) or chat is switched off (`off`).
    case paused(String)
    case problem(Int, String)
}

struct ChatSession: Decodable {
    struct Options: Decodable {
        var dataSaver: Bool?
        var blockScreenshots: Bool?
    }

    var token: String
    var expiresAt: String
    var state: String
    var theme: ChatTheme?
    var options: Options?
    var conversations: [ChatConversation]?

    var expires: Date { ChatMessage.iso.date(from: expiresAt) ?? ChatMessage.isoShort.date(from: expiresAt) ?? Date() }
}

struct ChatPage: Decodable {
    var conversation: ChatConversation?
    var messages: [ChatMessage]?
    var more: Bool?
    var conduct: ChatConduct?
}

/// Talks to /v1/chat with an hour-long session from the chat key, renewed before it runs out.
@MainActor
final class ChatApi {
    private let base: String
    private let chatKey: String
    private let installId: String
    private let deviceSecret: String?
    private let user: (id: String, hash: String?, expiresAt: Int?)?
    private let http: ChatHttp
    private var session: ChatSession?
    private var opening: Task<ChatSession, Error>?
    /// The customer's chat notification switch, sent with each session.
    var notify = true
    /// Set by the messenger: the session then carries its features and works while chat is paused.
    var messenger = false
    private var askedAsMessenger = false
    /// The session as the server sent it.
    private(set) var raw = Data()
    var userId: String? { user?.id }
    var paused: Bool { session?.state == "paused" }
    private static let pausedPaths = ["/v1/chat/state", "/v1/chat/inbox", "/v1/chat/tour", "/v1/chat/help"]

    init(endpoint: URL, chatKey: String, installId: String, user: (id: String, hash: String?, expiresAt: Int?)?, http: ChatHttp, deviceSecret: String? = nil) {
        var b = endpoint.absoluteString
        while b.hasSuffix("/") { b.removeLast() }
        base = b
        self.chatKey = chatKey
        self.installId = installId
        self.deviceSecret = deviceSecret
        self.user = user
        self.http = http
    }

    var token: String { session?.token ?? "" }

    private var sessionHeaders: [String: String] {
        var headers = ["authorization": "Bearer \(chatKey)", "content-type": "application/json"]
        headers[deviceSecretHeader] = deviceSecret
        return headers
    }

    private static func error(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    func open(force: Bool = false) async throws -> ChatSession {
        if !force, let s = session, askedAsMessenger == messenger, s.expires.timeIntervalSinceNow > 300 { return s }
        if let o = opening { return try await o.value }
        let asMessenger = messenger
        let task = Task { () throws -> ChatSession in
            var body: [String: Any] = ["installId": installId, "notify": notify]
            if asMessenger { body["client"] = ["messenger": 1] }
            if let u = user {
                body["userId"] = u.id
                if let h = u.hash { body["userHash"] = h }
                if let e = u.expiresAt { body["userHashExpiresAt"] = e }
            }
            let (status, data) = try await http.send("POST", URL(string: base + "/v1/chat/session")!, headers: sessionHeaders, body: try JSONSerialization.data(withJSONObject: body))
            let err = Self.error(data)
            if status == 402 { throw ChatError.paused(err["state"] as? String ?? "paused") }
            if status == 403, err["error"] as? String == "chat_not_enabled" { throw ChatError.paused("off") }
            if status != 200 { throw ChatError.problem(status, err["error"] as? String ?? "session_failed") }
            raw = data
            return try JSONDecoder().decode(ChatSession.self, from: data)
        }
        opening = task
        defer { opening = nil }
        let s = try await task.value
        session = s
        askedAsMessenger = asMessenger
        return s
    }

    func call(_ method: String, _ path: String, _ body: Data? = nil, retried: Bool = false) async throws -> Data {
        _ = try await open()
        if paused, !Self.pausedPaths.contains(where: path.hasPrefix) { throw ChatError.paused("paused") }
        var headers = ["authorization": "Bearer \(token)"]
        if body != nil { headers["content-type"] = "application/json" }
        let (status, data) = try await http.send(method, URL(string: base + path)!, headers: headers, body: body)
        if status == 401, !retried {
            _ = try await open(force: true)
            return try await call(method, path, body, retried: true)
        }
        if status == 402 { throw ChatError.paused("paused") }
        if status >= 300 { throw ChatError.problem(status, Self.error(data)["error"] as? String ?? "failed") }
        return data
    }

    func post(_ path: String, _ body: [String: Any]) async throws -> Data {
        try await call("POST", path, try JSONSerialization.data(withJSONObject: body))
    }

    func messages(_ conversationId: String?, since: Int? = nil, before: Int? = nil) async throws -> ChatPage {
        var q = URLComponents()
        q.queryItems = [conversationId.map { URLQueryItem(name: "conversationId", value: $0) }, since.map { URLQueryItem(name: "since", value: String($0)) }, before.map { URLQueryItem(name: "before", value: String($0)) }].compactMap { $0 }
        return try JSONDecoder().decode(ChatPage.self, from: try await call("GET", "/v1/chat/messages?" + (q.percentEncodedQuery ?? "")))
    }

    /// Uploads straight to storage with a short-lived link; our servers never see the bytes.
    func upload(_ conversationId: String?, kind: String, type: String, bytes: Data, onSent: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> (conversationId: String, key: String) {
        var body: [String: Any] = ["kind": kind, "type": type, "size": bytes.count]
        if let c = conversationId { body["conversationId"] = c }
        let link = (try JSONSerialization.jsonObject(with: try await post("/v1/chat/uploads", body))) as? [String: Any] ?? [:]
        guard let url = (link["url"] as? String).flatMap(URL.init(string:)), let key = link["key"] as? String, let conv = link["conversationId"] as? String else { throw ChatError.problem(500, "upload_failed") }
        let status = try await http.put(url, headers: ["content-type": type], body: bytes, onSent: onSent)
        if status >= 300 { throw ChatError.problem(status, "upload_failed") }
        return (conv, key)
    }

    func mediaUrl(_ key: String) async throws -> URL? {
        let q = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
        let out = (try JSONSerialization.jsonObject(with: try await call("GET", "/v1/chat/media?key=" + q))) as? [String: Any]
        return (out?["url"] as? String).flatMap(URL.init(string:))
    }
}
