import XCTest
@testable import FtEngage

final class InboxTests: XCTestCase {
    final class Reading: EngageTransport, EngageReader, @unchecked Sendable {
        let inner = FakeTransport()
        var reads: [String] = []
        var feed = ""
        func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { try await inner.post(url, headers: headers, body: body) }
        func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
            reads.append(url.path)
            return (200, Data(feed.utf8))
        }
    }

    func testTheInboxIsReadAndActionsTellTheServer() async throws {
        let t = Reading()
        t.feed = #"{"unread":1,"messages":[{"id":"m1","title":"Your card","body":"Order it","imageUrl":"https://cdn.example.com/c.png","deepLink":"kudi://cards","createdAt":"2026-12-02T10:00:00.000Z","read":false},{"id":"m2","title":"Old","read":true},{"title":"no id"}]}"#
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: MemoryStorage(), transport: t)
        let inbox = await engage.inbox()
        XCTAssertEqual(inbox?.messages.map(\.id), ["m1", "m2"])
        XCTAssertEqual(inbox?.unread, 1)
        XCTAssertEqual(inbox?.messages.first?.deepLink, "kudi://cards")
        XCTAssertEqual(inbox?.messages.first?.imageUrl?.host, "cdn.example.com")
        XCTAssertNotNil(inbox?.messages.first?.createdAt)
        XCTAssertEqual(t.reads.last, "/v1/inbox")
        let read = await engage.markInboxRead(["m1"])
        let removed = await engage.removeFromInbox(["m2"])
        let nothing = await engage.markInboxRead([])
        XCTAssertEqual([read, removed, nothing], [true, true, false])
        let posts = t.inner.sent.filter { $0.path.hasPrefix("/v1/inbox/") }
        XCTAssertEqual(posts.map(\.path), ["/v1/inbox/read", "/v1/inbox/delete"])
        XCTAssertEqual(posts.first?.body["ids"] as? [String], ["m1"])
        XCTAssertNil(Inbox.parse(Data("nope".utf8)))
    }

    func testACardKeepsItsButtonsCategoryPinAndExpiry() throws {
        let feed = #"{"messages":[{"id":"m1","title":"Offer","category":"Offers","pinned":true,"expiresAt":"2026-12-04T10:00:00Z","buttons":[{"label":"Pay","link":"/pay"},{"link":"/nameless"},{"label":"Later"}]},{"id":"m2","title":"Old"}]}"#
        let messages = try XCTUnwrap(Inbox.parse(Data(feed.utf8))).messages
        XCTAssertEqual(messages[0].buttons, [InboxButton(label: "Pay", link: "/pay"), InboxButton(label: "Later", link: nil)])
        XCTAssertEqual(messages[0].category, "Offers")
        XCTAssertTrue(messages[0].pinned)
        XCTAssertNotNil(messages[0].expiresAt)
        XCTAssertTrue(messages[1].buttons.isEmpty)
        XCTAssertFalse(messages[1].pinned)
    }

    func testATappedPushGivesBackItsDeepLink() async throws {
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: MemoryStorage(), transport: FakeTransport())
        let link = await engage.pushOpened(["stepId": "s1", "deepLink": "kudi://cards"])
        let none = await engage.pushOpened(["stepId": "s2"])
        XCTAssertEqual(link, "kudi://cards")
        XCTAssertNil(none)
        XCTAssertNil(pushLink(["deepLink": String(repeating: "x", count: 501)]))
    }
}
