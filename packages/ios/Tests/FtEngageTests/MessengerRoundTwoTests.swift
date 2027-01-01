import Foundation
import XCTest
@testable import FtEngage

private final class ExtrasServer: ChatHttp, @unchecked Sendable {
    private let lock = NSLock()
    var asked: [String] = []
    var bodies: [[String: Any]] = []

    private func answer(_ method: String, _ url: URL, _ body: Data?) -> (Int, Data) {
        lock.withLock {
            asked.append("\(method) \(url.path)")
            if let b = body.flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) { bodies.append(b) }
            var out: [String: Any] = [:]
            var status = 200
            switch url.path {
            case "/v1/chat/session":
                out = ["state": "active", "token": "t", "expiresAt": ChatMessage.iso.string(from: Date().addingTimeInterval(3600)), "conversations": []]
            case "/v1/chat/help": out = ["mostRead": [["id": "a1", "title": "Refunds", "topic": "Money", "summary": "Days"]], "articles": []]
            case "/v1/chat/help/a1": out = ["id": "a1", "title": "Refunds", "body": ["Five days."], "steps": []]
            case "/v1/chat/conversations/c1/mute": status = 403; out = ["error": "mute_off"]
            case "/v1/chat/conversations/c1/email": status = 409; out = ["error": "no_email"]
            default: break
            }
            return (status, try! JSONSerialization.data(withJSONObject: out))
        }
    }

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) { answer(method, url, body) }
    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
}

@MainActor
final class MessengerRoundTwoTests: XCTestCase {
    func testServedHelpMuteEmailAndTopics() async throws {
        let server = ExtrasServer()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: MemoryStorage(), http: server)
        let data = MessengerData(chat: chat, jitter: { 0 })

        let found = try await data.servedHelp.search("")
        XCTAssertEqual(found.map(\.title), ["Refunds"])
        let full = try await data.servedHelp.article("a1")
        XCTAssertEqual(full?.body, ["Five days."])

        let muted = await data.setChatMuted("c1", true)
        XCTAssertFalse(muted)
        XCTAssertTrue(data.snapshot.features.mutedChats.isEmpty)
        let line = await data.emailChat("c1")
        XCTAssertEqual(line, "There is no email address on your account.")

        chat.openNewConversation()
        chat.send("Cards", topicId: "t1")
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(server.bodies.contains { $0["topicId"] as? String == "t1" })

        let features = MessengerFeatures(["topics": [["id": "t1", "title": "Cards"], ["title": "no id"]], "mute": true])
        XCTAssertEqual(features.topics.map(\.title), ["Cards"])
        XCTAssertTrue(features.mute)
    }
}
