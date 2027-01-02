import Foundation
import XCTest
@testable import FtEngage

private final class RefusingServer: ChatHttp, @unchecked Sendable {
    private let lock = NSLock()
    private var isRefused = false
    private var isDown = false
    var refused: Bool {
        get { lock.withLock { isRefused } }
        set { lock.withLock { isRefused = newValue } }
    }
    var down: Bool {
        get { lock.withLock { isDown } }
        set { lock.withLock { isDown = newValue } }
    }

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        if down { throw URLError(.notConnectedToInternet) }
        let conversation: [String: Any] = ["id": "c1", "state": "open", "createdAt": ChatMessage.iso.string(from: Date()), "lastSeq": 0]
        var status = 200
        var out: [String: Any] = [:]
        switch url.path {
        case "/v1/chat/session": out = ["token": "t", "expiresAt": ChatMessage.iso.string(from: Date().addingTimeInterval(3600)), "state": "active", "theme": [String: Any](), "options": [String: Any](), "conversations": [conversation]]
        case "/v1/chat/messages": out = ["conversation": conversation, "messages": [Any](), "more": false]
        case "/v1/chat/state": out = ["state": "active", "features": ["chats": true, "history": true]]
        case "/v1/chat/history":
            if refused { status = 403; out = ["error": "identity_required"] } else { out = ["chats": [Any]()] }
        default: break
        }
        return (status, try JSONSerialization.data(withJSONObject: out))
    }
    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
}

@MainActor
final class MessengerRefusalTests: XCTestCase {
    private func start(_ server: RefusingServer, _ store: MemoryStorage, _ user: String?) async -> FtEngageChat {
        await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: store, installId: "inst_1", userId: user, http: server)
    }

    func testARefusedListStaysRefusedUntilItCanBeRead() async {
        let server = RefusingServer()
        server.refused = true
        let data = MessengerData(chat: await start(server, MemoryStorage(), "ada"), jitter: { 0 })
        await data.start()
        await data.loadHistory()
        await data.loadState()
        XCTAssertEqual(data.snapshot.status, "signin")

        server.refused = false
        await data.reload()
        XCTAssertEqual(data.snapshot.status, "ready")
    }

    private func leftBehind(_ next: String?) async {
        let server = RefusingServer()
        let store = MemoryStorage()
        let first = await start(server, store, "ada")
        server.down = true
        first.send("only mine")
        try? await Task.sleep(nanoseconds: 100_000_000)
        let chat = await start(server, store, next)
        XCTAssertNil(chat.snapshot.conversation)
        XCTAssertTrue(chat.snapshot.messages.isEmpty)
    }

    func testKeptChatsAreNotShownToAnotherPerson() async { await leftBehind("bayo") }

    func testKeptChatsAreNotShownAfterSigningOut() async { await leftBehind(nil) }
}
