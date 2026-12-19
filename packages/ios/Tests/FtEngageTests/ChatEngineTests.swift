import Foundation
import XCTest
@testable import FtEngage

final class FakeChatServer: ChatHttp, @unchecked Sendable {
    private let lock = NSLock()
    var online = true
    var paused = false
    var conversation: [String: Any]?
    var messages: [[String: Any]] = []
    var puts = 0
    var calls: [String] = []
    var screenCalls: [String] = []
    var colors: [String: Any]?
    var sessionBodies: [[String: Any]] = []
    var conduct: [String: Any]?

    private func json(_ o: Any) -> Data { try! JSONSerialization.data(withJSONObject: o) }

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        try lock.withLock { try respond(method, url, body) }
    }

    private func respond(_ method: String, _ url: URL, _ body: Data?) throws -> (Int, Data) {
        if !online { throw URLError(.notConnectedToInternet) }
        calls.append("\(method) \(url.path)")
        let b = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        if paused { return (402, json(["error": "chat_paused", "state": "paused"])) }
        switch (method, url.path) {
        case ("POST", "/v1/chat/session"):
            sessionBodies.append(b)
            var theme: [String: Any] = ["teamName": "Acme Support", "greeting": "Hi!"]
            if let colors { theme["colors"] = colors; theme["palette"] = "berry" }
            return (200, json(["token": "cs1.t", "expiresAt": ChatMessage.iso.string(from: Date().addingTimeInterval(3600)), "state": "trial", "theme": theme, "options": ["dataSaver": false], "conversations": conversation.map { [$0] } ?? []]))
        case ("POST", "/v1/chat/messages"):
            if b["body"] as? String == String(repeating: "x", count: 10) { return (400, json(["error": "too_long"])) }
            if let dup = messages.first(where: { $0["clientId"] as? String == b["clientId"] as? String }) {
                return (200, json(["conversation": conversation!, "messages": [dup]]))
            }
            if conversation == nil { conversation = ["id": "c1", "state": "bot", "lastSeq": 0] }
            let seq = (conversation!["lastSeq"] as! Int) + 1
            conversation!["lastSeq"] = seq
            var m: [String: Any] = ["id": "m\(seq)", "seq": seq, "kind": b["kind"] ?? "text", "author": "customer", "body": b["body"] ?? "", "clientId": b["clientId"] ?? "", "at": ChatMessage.iso.string(from: Date())]
            if let r = b["replyTo"] { m["replyTo"] = r }
            if let a = b["attachment"] { m["attachment"] = a }
            messages.append(m)
            var out: [String: Any] = ["conversation": conversation!, "messages": [m]]
            if let conduct { out["conduct"] = conduct }
            return (200, json(out))
        case ("GET", "/v1/chat/messages"):
            return (200, json(["conversation": (conversation as Any?) ?? NSNull(), "messages": messages]))
        case ("POST", "/v1/chat/uploads"):
            return (200, json(["conversationId": "c1", "key": "chat/c1/abc", "url": "https://storage.test/put"]))
        case ("POST", "/v1/chat/end"):
            conversation?["state"] = "ended"
            conversation?["endedBy"] = "customer"
            return (200, json(["conversation": conversation!]))
        case ("POST", "/v1/chat/rating"):
            conversation?["rating"] = b["rating"]
            return (200, json(["conversation": conversation!]))
        case ("POST", "/v1/chat/screen"), ("POST", "/v1/chat/screen/frame"):
            screenCalls.append("\(url.path) \(b["action"] as? String ?? (b["frame"] as? String ?? ""))")
            return (200, json(["ok": true]))
        default:
            return (200, json(["ok": true]))
        }
    }

    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        lock.withLock {
            puts += 1
            return 200
        }
    }
}

@MainActor
final class ChatEngineTests: XCTestCase {
    private let endpoint = URL(string: "https://api.test")!

    func testSendsTextAndPicturesAndShowsTheTheme() async {
        let server = FakeChatServer()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        XCTAssertEqual(chat.snapshot.status, "ready")
        XCTAssertEqual(chat.snapshot.theme.teamName, "Acme Support")
        chat.send("  My transfer failed  ")
        await waitFor { chat.snapshot.messages.first?.pending != true && !chat.snapshot.messages.isEmpty }
        XCTAssertEqual(chat.snapshot.messages.map(\.body), ["My transfer failed"])
        XCTAssertEqual(chat.snapshot.conversation?.id, "c1")
        chat.sendMedia("image", bytes: Data([1, 2, 3]), type: "image/jpeg", extra: ChatAttachment(mime: "image/jpeg", w: 4, h: 3), replyTo: "m1")
        await waitFor { chat.snapshot.messages.count == 2 && chat.snapshot.messages.allSatisfy { $0.pending != true } }
        XCTAssertEqual(server.puts, 1)
        XCTAssertEqual(chat.snapshot.messages.last?.attachment?.key, "chat/c1/abc")
        XCTAssertEqual(chat.snapshot.messages.last?.replyTo, "m1")
    }

    func testOfflineMessagesSurviveARestartAndSendOnce() async {
        let server = FakeChatServer()
        server.online = false
        let store = MemoryStorage()
        let first = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: store, http: server)
        XCTAssertEqual(first.snapshot.status, "offline")
        first.send("Hello from the bus")
        await waitFor { first.snapshot.messages.first?.failed == true }
        XCTAssertEqual(first.snapshot.messages.first?.pending, true)
        first.dispose()

        server.online = true
        let second = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: store, http: server)
        defer { second.dispose() }
        await waitFor { second.snapshot.messages.first?.pending != true && !second.snapshot.messages.isEmpty }
        XCTAssertEqual(server.messages.count, 1)
        XCTAssertEqual(second.snapshot.messages.map(\.body), ["Hello from the bus"])
    }

    func testFoulLanguageBringsAConductNoticeThatIsClearedOnceSeen() async {
        let server = FakeChatServer()
        server.conduct = ["level": "warning", "strikes": 1, "text": "Warning 1 of 2."]
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        XCTAssertNil(chat.snapshot.conduct)
        chat.send("this is rubbish")
        await waitFor { chat.snapshot.conduct != nil }
        XCTAssertEqual(chat.snapshot.conduct, ChatConduct(level: "warning", strikes: 1, text: "Warning 1 of 2."))
        XCTAssertFalse(chat.snapshot.conduct!.strict)
        chat.dismissConduct()
        XCTAssertNil(chat.snapshot.conduct)
    }

    func testEndingLocksTheChatAndRatingIsSaved() async {
        let server = FakeChatServer()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        chat.send("Hi")
        await waitFor { chat.snapshot.conversation != nil }
        await chat.end()
        XCTAssertEqual(chat.snapshot.conversation?.ended, true)
        chat.send("Still there?")
        XCTAssertEqual(chat.snapshot.messages.count, 1, "an ended chat takes no new messages")
        await chat.rate(5, comment: "Quick help")
        XCTAssertEqual(chat.snapshot.conversation?.rating, 5)
        chat.startNewChat()
        XCTAssertNil(chat.snapshot.conversation)
        XCTAssertEqual(chat.snapshot.earlier.first?.id, "c1")
    }

    func testPausedTrialShowsPaused() async {
        let server = FakeChatServer()
        server.paused = true
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        XCTAssertEqual(chat.snapshot.status, "paused")
    }

    static func mode(_ header: String) -> [String: String] {
        ["background": "#F5F6F8", "header": header, "onHeader": "#FFFFFF", "accent": header, "onAccent": "#FFFFFF", "mine": "#F8E4EC", "onMine": "#0A0B0E",
         "theirs": "#FFFFFF", "onTheirs": "#0A0B0E", "muted": "#5A606B", "tick": "#A1265A", "link": "#A1265A"]
    }

    func testServerPaletteAndTheNotificationSwitchIsSentAndRemembered() async {
        let server = FakeChatServer()
        server.colors = ["light": Self.mode("#C02E6B"), "dark": Self.mode("#5A1532")]
        let storage = MemoryStorage()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: storage, http: server)
        XCTAssertEqual(chat.snapshot.theme.palette, "berry")
        XCTAssertEqual(chat.snapshot.theme.colors?.light.header, "#C02E6B")
        XCTAssertEqual(chat.snapshot.theme.colors?.dark.header, "#5A1532")
        XCTAssertEqual(server.sessionBodies.last?["notify"] as? Bool, true)
        await chat.setNotifications(false)
        XCTAssertFalse(chat.snapshot.notify)
        XCTAssertEqual(server.sessionBodies.last?["notify"] as? Bool, false)
        chat.dispose()
        let again = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: storage, http: server)
        XCTAssertFalse(again.snapshot.notify, "remembered on the device")
        again.dispose()
        let bad = try? JSONDecoder().decode(ChatTheme.self, from: try! JSONSerialization.data(withJSONObject: ["colors": ["light": ["header": "red"], "dark": Self.mode("#111111")]]))
        XCTAssertNil(bad?.colors, "a half-formed palette is ignored")
    }

    func testTheAITypesAsAIAssistantAndRepPhotosArrive() async {
        let server = FakeChatServer()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        chat.send("Hi")
        await waitFor { chat.snapshot.conversation != nil }
        func event(_ e: [String: Any]) { chat.onEvent(e, try! JSONSerialization.data(withJSONObject: e)) }
        event(["type": "typing", "on": true, "name": NSNull()])
        XCTAssertEqual(chat.snapshot.agentTyping, "AI assistant")
        event(["type": "message", "message": ["id": "m2", "seq": 2, "kind": "text", "author": "bot", "body": "Hello", "at": ChatMessage.iso.string(from: Date())]])
        XCTAssertNil(chat.snapshot.agentTyping)
        event(["type": "conversation", "conversation": ["id": "c1", "state": "agent", "agentName": "Ada", "agentAvatarUrl": "https://api.test/v1/chat/avatar/p/u?v=1", "lastSeq": 2]])
        XCTAssertEqual(chat.snapshot.conversation?.agentAvatarUrl, "https://api.test/v1/chat/avatar/p/u?v=1")
        event(["type": "message", "message": ["id": "m3", "seq": 3, "kind": "system", "author": "system", "body": "Ada joined the chat", "meta": ["event": "joined", "name": "Ada", "avatarUrl": "https://api.test/a"], "at": ChatMessage.iso.string(from: Date())]])
        XCTAssertEqual(chat.snapshot.messages.last?.meta?.avatarUrl, "https://api.test/a")
        XCTAssertEqual(chatPushConversation(["ftengage_type": "chat", "conversationId": "0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b"]), "0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b")
        XCTAssertNil(chatPushConversation(["conversationId": "0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b"]))
    }

    func testLiveEventsUpdateTypingTicksAndMessages() async {
        let server = FakeChatServer()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        chat.send("Hi")
        await waitFor { chat.snapshot.conversation != nil }
        func event(_ e: [String: Any]) { chat.onEvent(e, try! JSONSerialization.data(withJSONObject: e)) }
        event(["type": "typing", "on": true, "name": "Ada"])
        XCTAssertEqual(chat.snapshot.agentTyping, "Ada")
        event(["type": "message", "message": ["id": "m2", "seq": 2, "kind": "text", "author": "agent", "authorName": "Ada", "body": "On it", "at": ChatMessage.iso.string(from: Date())]])
        XCTAssertNil(chat.snapshot.agentTyping)
        XCTAssertEqual(chat.snapshot.messages.last?.body, "On it")
        XCTAssertEqual(chat.snapshot.conversation?.lastSeq, 2)
        event(["type": "cursor", "customerDeliveredSeq": 2, "customerReadSeq": 2, "agentReadSeq": 1])
        XCTAssertEqual(chat.snapshot.conversation?.agentReadSeq, 1)
    }

    func testAReplyToAPendingMessagePointsAtItsStoredCopyAndARefusedMessageLeavesTheQueue() async {
        let server = FakeChatServer()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        chat.send("first")
        let pendingId = chat.snapshot.messages[0].id
        chat.send("quoting the first", replyTo: pendingId)
        chat.send(String(repeating: "x", count: 10))
        chat.send("after the refused one")
        await waitFor { server.messages.count == 3 && chat.snapshot.messages.allSatisfy { $0.pending != true } }
        XCTAssertEqual(server.messages[1]["replyTo"] as? String, "m1")
        XCTAssertEqual(chat.snapshot.messages.map(\.body), ["first", "quoting the first", "after the refused one"])
        XCTAssertEqual(chat.snapshot.error, "too_long")
    }

    func testScreenSharingAskAgreeFramePointStop() async {
        let server = FakeChatServer()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: endpoint, storage: MemoryStorage(), http: server)
        defer { chat.dispose() }
        chat.send("The pay button does nothing")
        await waitFor { chat.snapshot.conversation != nil }
        let none = await chat.sendScreenFrame("data:image/jpeg;base64,AA==")
        XCTAssertFalse(none, "nothing is sent before the customer agrees")
        func event(_ e: [String: Any]) { chat.onEvent(e, try! JSONSerialization.data(withJSONObject: e)) }
        event(["type": "screen", "action": "ask", "data": "Ada"])
        XCTAssertEqual(chat.snapshot.screen, "asked")
        XCTAssertEqual(chat.snapshot.screenAskedBy, "Ada")
        await chat.answerScreenShare(accept: true)
        XCTAssertEqual(chat.snapshot.screen, "on")
        let sent = await chat.sendScreenFrame("data:image/jpeg;base64,AA==")
        XCTAssertTrue(sent)
        event(["type": "screen", "action": "point", "data": "0.5000,0.2500"])
        XCTAssertEqual(chat.snapshot.point?.x, 0.5)
        XCTAssertEqual(chat.snapshot.point?.y, 0.25)
        await chat.stopScreenShare()
        XCTAssertNil(chat.snapshot.screen)
        XCTAssertEqual(server.screenCalls, ["/v1/chat/screen accept", "/v1/chat/screen/frame data:image/jpeg;base64,AA==", "/v1/chat/screen stop"])
    }

    private func waitFor(_ ok: @escaping () -> Bool, timeout: TimeInterval = 3) async {
        let end = Date().addingTimeInterval(timeout)
        while !ok(), Date() < end { try? await Task.sleep(nanoseconds: 10_000_000) }
    }
}
