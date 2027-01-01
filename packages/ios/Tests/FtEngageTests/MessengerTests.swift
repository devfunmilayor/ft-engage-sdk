import Foundation
import XCTest
@testable import FtEngage

private final class MessengerServer: ChatHttp, @unchecked Sendable {
    private let lock = NSLock()
    var asked: [String] = []
    var clients: [Any] = []
    var state = "active"

    private func answer(_ method: String, _ url: URL, _ body: Data?) -> (Int, Data) {
        lock.withLock {
            asked.append("\(method) \(url.path)")
            let b = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            let features: [String: Any] = ["chats": true, "calls": true, "customerCalls": true, "history": true, "inbox": true, "walkthrough": ["on": true, "version": 2], "tabs": ["order": ["chats", "calls", "updates", "help"]]]
            let whole: [String: Any] = ["state": state, "features": features, "badges": ["chats": 2, "missedCalls": 1, "inbox": 1], "theme": ["teamName": "Acme"]]
            var out: [String: Any] = [:]
            var status = 200
            switch url.path {
            case "/v1/chat/session":
                if let c = b["client"] { clients.append(c) }
                out = whole.merging(["token": "t", "expiresAt": ChatMessage.iso.string(from: Date().addingTimeInterval(3600)), "conversations": []]) { a, _ in a }
            case "/v1/chat/state": out = whole
            case "/v1/chat/history": out = ["chats": [["id": "c1", "state": "agent", "unread": 2, "lastMessage": ["preview": "Hello"]]]]
            case "/v1/chat/calls":
                if method == "POST" { status = 409; out = ["error": "minutes_used"] } else {
                    out = ["calls": (url.query ?? "").contains("missed") ? [] : [["id": "k1", "conversationId": "c1", "direction": "missed", "startedAt": ""]]]
                }
            case "/v1/chat/inbox": out = ["messages": [["id": "u1", "title": "News", "body": "Hi", "read": false]]]
            default: break
            }
            return (status, try! JSONSerialization.data(withJSONObject: out))
        }
    }

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) { answer(method, url, body) }
    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
}

@MainActor
final class MessengerTests: XCTestCase {
    private func start(_ server: MessengerServer, live: URL? = nil) async -> (FtEngageChat, MessengerData) {
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, liveEndpoint: live, storage: MemoryStorage(), http: server)
        return (chat, MessengerData(chat: chat, jitter: { 0 }))
    }

    func testAPinnedChatStaysPinnedOnThisDevice() async {
        let (chat, data) = await start(MessengerServer())
        await data.start()
        data.togglePin("c1")
        let again = MessengerData(chat: chat, jitter: { 0 })
        await again.start()
        XCTAssertEqual(again.snapshot.pins, ["c1"])
        again.togglePin("c1")
        XCTAssertTrue(again.snapshot.pins.isEmpty)
    }

    func testReadsOnlyWhatChangedAndKeepsTheTourOnTheDevice() async {
        let server = MessengerServer()
        let (chat, data) = await start(server)
        await data.start()
        XCTAssertEqual(server.clients.count, 1)
        XCTAssertEqual(data.snapshot.status, "ready")
        XCTAssertEqual(data.snapshot.badges.chats, 2)
        XCTAssertEqual(visibleTabs(data.snapshot.features, help: true), [.chats, .calls, .updates])
        await data.loadCalls()
        await data.seeCalls()
        XCTAssertEqual(data.snapshot.badges.missedCalls, 0)
        await data.loadCalls(.missed)
        XCTAssertEqual(data.snapshot.calls, [])
        await data.loadInbox()
        await data.readInbox(["u1"])
        XCTAssertEqual(data.snapshot.badges.inbox, 0)

        XCTAssertTrue(data.tourDue)
        await data.saveTour("skipped", step: 1)
        XCTAssertFalse(data.tourDue)
        XCTAssertTrue(server.asked.contains("PUT /v1/chat/tour"))

        server.asked = []
        data.overview(["inbox"])
        await data.settled()
        XCTAssertEqual(server.asked, ["GET /v1/chat/state", "GET /v1/chat/inbox"])
        data.dispose()
        chat.dispose()
    }

    func testAPausedPlanStopsChatOnly() async {
        let server = MessengerServer()
        server.state = "paused"
        let (_, data) = await start(server)
        await data.start()
        XCTAssertEqual(data.snapshot.status, "paused")
        await data.loadInbox()
        XCTAssertEqual(data.snapshot.inbox?.count, 1)
        await data.loadHistory()
        XCTAssertFalse(server.asked.contains("GET /v1/chat/history"))
        XCTAssertEqual(visibleTabs(MessengerFeatures(), help: false), [.chats])
    }

    func testARefusedCallSaysWhyAndADeclinedOneTellsTheServer() async {
        let server = MessengerServer()
        let (chat, data) = await start(server, live: URL(string: "ws://127.0.0.1:1/graphql")!)
        let none: CallAudioFactory = { _ in fatalError("no audio before the server agrees") }
        let refused = MessengerCall(data: data, name: "Tobi", factory: none)
        await refused.start("c1")
        XCTAssertEqual(refused.phase, .refused)
        XCTAssertEqual(refused.refusal, "minutes_used")
        let ringing = MessengerCall(data: data, name: "Tobi", ringingId: "k9", factory: none)
        await ringing.end(action: "decline")
        XCTAssertTrue(server.asked.contains("POST /v1/chat/calls/k9/decline"))
        XCTAssertEqual(ringing.phase, .ended)
        data.dispose()
        chat.dispose()
    }
}

private final class TicketServer: ChatHttp, @unchecked Sendable {
    private let lock = NSLock()
    var asked: [String] = []
    var refuse = false

    private func answer(_ method: String, _ url: URL) -> (Int, Data) {
        lock.withLock {
            asked.append("\(method) \(url.path)")
            let whole: [String: Any] = ["state": "active", "features": ["chats": true, "tickets": true, "reactions": true]]
            let line: [String: Any] = ["id": "m1", "seq": 1, "kind": "text", "author": "agent", "body": "Done.", "reactions": []]
            let ticket: [String: Any] = ["id": "t1", "number": 12, "subject": "Transfer not received", "status": "resolved", "conversationId": "c1"]
            var out: [String: Any] = [:]
            var status = 200
            switch url.path {
            case "/v1/chat/session":
                out = whole.merging(["token": "t", "expiresAt": ChatMessage.iso.string(from: Date().addingTimeInterval(3600)), "conversations": [["id": "c1", "state": "agent"]]]) { a, _ in a }
            case "/v1/chat/state": out = whole
            case "/v1/chat/messages": out = ["conversation": ["id": "c1", "state": "agent"], "messages": [line]]
            case "/v1/chat/tickets": out = ["tickets": [ticket]]
            case "/v1/chat/tickets/t1": out = ticket.merging(["timeline": [["at": "2027-01-01T09:00:00Z", "status": "open"]]]) { a, _ in a }
            case "/v1/chat/messages/m1/reaction":
                if refuse { status = 403; out = ["error": "reactions_off"] } else {
                    out = ["message": line.merging(["reactions": method == "PUT" ? [["emoji": "👍", "by": "customer"]] : []]) { _, b in b }]
                }
            default: break
            }
            return (status, try! JSONSerialization.data(withJSONObject: out))
        }
    }

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) { answer(method, url) }
    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
}

@MainActor
final class TicketsAndReactionsTests: XCTestCase {
    private func start(_ server: TicketServer) async -> FtEngageChat {
        await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: MemoryStorage(), http: server)
    }

    func testTicketsAreUnknownUntilAskedForAndCarryATimeline() async {
        let server = TicketServer()
        let chat = await start(server)
        let data = MessengerData(chat: chat, jitter: { 0 })
        await data.start()
        XCTAssertNil(data.snapshot.tickets)
        await data.loadTickets()
        XCTAssertEqual(data.snapshot.tickets?.first?.number, 12)
        let one = await data.ticket("t1")
        XCTAssertEqual(one?.timeline.count, 1)
        data.dispose()
        chat.dispose()
    }

    func testAReactionIsPutRemovedAndPutBackWhenRefused() async {
        let server = TicketServer()
        let chat = await start(server)
        await chat.refresh()
        var ok = await chat.react("m1", "👍")
        XCTAssertTrue(ok)
        XCTAssertEqual(chat.snapshot.messages.first?.myReaction, "👍")
        ok = await chat.react("m1", nil)
        XCTAssertNil(chat.snapshot.messages.first?.myReaction)
        XCTAssertTrue(server.asked.contains("DELETE /v1/chat/messages/m1/reaction"))
        server.refuse = true
        ok = await chat.react("m1", "👍")
        XCTAssertFalse(ok)
        XCTAssertNil(chat.snapshot.messages.first?.myReaction)
        chat.dispose()
    }
}
