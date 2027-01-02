import Foundation
import XCTest
@testable import FtEngage

/// Two open chats, answers that can be held back, and a record of where each message went.
private final class SlowServer: ChatHttp, @unchecked Sendable {
    private let lock = NSLock()
    private var isDown = false
    private var holding: Set<String> = []
    private var sent: [String?] = []

    var down: Bool {
        get { lock.withLock { isDown } }
        set { lock.withLock { isDown = newValue } }
    }
    var sentTo: [String?] { lock.withLock { sent } }
    func hold(_ key: String) { _ = lock.withLock { holding.insert(key) } }
    func release(_ key: String) { _ = lock.withLock { holding.remove(key) } }
    private func held(_ key: String) -> Bool { lock.withLock { holding.contains(key) } }

    private func conversation(_ id: String) -> [String: Any] {
        ["id": id, "state": "agent", "createdAt": ChatMessage.iso.string(from: Date()), "lastSeq": 1, "customerReadSeq": 1]
    }

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        if down { throw URLError(.notConnectedToInternet) }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let asked = query.first { $0.name == "conversationId" }?.value ?? ""
        let q = query.first { $0.name == "q" }?.value ?? ""
        let key = "\(method) \(url.path) \(asked)\(q)".trimmingCharacters(in: .whitespaces)
        while held(key) { try await Task.sleep(nanoseconds: 5_000_000) }
        var out: [String: Any] = [:]
        switch (method, url.path) {
        case (_, "/v1/chat/session"):
            out = ["token": "t", "expiresAt": ChatMessage.iso.string(from: Date().addingTimeInterval(3600)), "state": "active", "theme": [String: Any](), "options": [String: Any](), "conversations": [conversation("a"), conversation("b")]]
        case (_, "/v1/chat/history"): out = ["chats": [["id": "found_\(q)", "state": "agent"]]]
        case ("GET", "/v1/chat/messages"):
            let id = asked.isEmpty ? "a" : asked
            out = ["conversation": conversation(id), "messages": [["id": "m_\(id)", "seq": 1, "kind": "text", "author": "agent", "body": "hello from \(id)", "at": ChatMessage.iso.string(from: Date())]], "more": false]
        case (_, "/v1/chat/messages"):
            let to = (body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["conversationId"] as? String
            lock.withLock { sent.append(to) }
            out = ["conversation": conversation(to ?? "n"), "messages": [Any]()]
        default: break
        }
        return (200, try JSONSerialization.data(withJSONObject: out))
    }
    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
}

@MainActor
final class ChatSlowNetworkTests: XCTestCase {
    private func tick() async { try? await Task.sleep(nanoseconds: 60_000_000) }

    private func onA(_ server: SlowServer) async -> FtEngageChat {
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: MemoryStorage(), http: server)
        await chat.view("a")
        return chat
    }

    private func bodies(_ chat: FtEngageChat) -> [String] { chat.snapshot.messages.map(\.body) }

    func testAMessageGoesToTheChatItWasWrittenIn() async {
        let server = SlowServer()
        let chat = await onA(server)
        server.down = true
        chat.send("for a")
        await tick()
        server.down = false
        await chat.view("b")
        await chat.refresh()
        await tick()
        XCTAssertEqual(server.sentTo, ["a"])
        XCTAssertEqual(chat.snapshot.conversation?.id, "b")
        XCTAssertEqual(bodies(chat), ["hello from b"])
    }

    func testALateReplyDoesNotBringBackTheChatThatWasLeft() async {
        let server = SlowServer()
        let chat = await onA(server)
        server.hold("GET /v1/chat/messages a")
        let refreshing = Task { await chat.refresh() }
        await tick()
        await chat.view("b")
        server.release("GET /v1/chat/messages a")
        await refreshing.value
        XCTAssertEqual(chat.snapshot.conversation?.id, "b")
        XCTAssertEqual(bodies(chat), ["hello from b"])
    }

    func testASlowSearchDoesNotReplaceTheOneTypedAfterIt() async {
        let server = SlowServer()
        let data = MessengerData(chat: await onA(server), jitter: { 0 })
        server.hold("GET /v1/chat/history re")
        let first = Task { await data.loadHistory("re") }
        await tick()
        await data.loadHistory("refund")
        server.release("GET /v1/chat/history re")
        await first.value
        XCTAssertEqual(data.snapshot.query, "refund")
        XCTAssertEqual(data.snapshot.history?.first?.id, "found_refund")
    }
}
