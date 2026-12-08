import XCTest
@testable import FtEngage

final class SupportChatTests: XCTestCase {
    final class Chat: EngageTransport, EngageReader, EngageExchanger, @unchecked Sendable {
        var posts: [(String, [String: Any])] = []
        var handoff = 200
        let reply = #"{"conversation":{"id":"c1","status":"bot"},"messages":[{"id":"m1","author":"customer","body":"Hi","at":"2026-12-08T10:00:00.000Z"},{"id":"m2","author":"bot","body":"Hello!","at":"2026-12-08T10:00:01.000Z"},{"id":"x","author":"hacker","body":"no","at":"now"}]}"#
        func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
            posts.append((url.path, (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]))
            return url.path == "/v1/support/chat/handoff" ? handoff : 200
        }
        func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) { (200, Data(reply.utf8)) }
        func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
            if url.path == "/v1/graphql" { return (404, Data()) }
            posts.append((url.path, (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]))
            return (200, Data(reply.utf8))
        }
    }

    func testTheCustomerChatsWithTheAIAgentAndAsksForAPerson() async throws {
        let t = Chat()
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: MemoryStorage(), transport: t)
        let chat = await engage.supportChat()
        XCTAssertEqual(chat?.messages.map(\.author), ["customer", "bot"])
        XCTAssertTrue(chat?.messages.first?.mine ?? false)
        let after = await engage.sendSupportMessage("  Hi ", current: SupportChat(id: "c1", status: "bot", messages: [chat!.messages[0]], call: nil))
        XCTAssertEqual(after?.messages.map(\.id), ["m1", "m2"])
        XCTAssertEqual(t.posts.last?.1["body"] as? String, "Hi")
        let empty = await engage.sendSupportMessage("   ")
        XCTAssertNil(empty)
        let ok = await engage.talkToPerson()
        t.handoff = 402
        let full = await engage.talkToPerson()
        XCTAssertEqual([ok, full], [.connecting, .teamUnavailable])
        let live = SupportChat.live(["id": "c1", "status": "assigned", "messages": [], "call": ["id": "k1", "status": "ringing", "startedBy": "agent"]])
        XCTAssertEqual(live?.call?.id, "k1")
        XCTAssertTrue(live?.withPerson ?? false)
    }
}
