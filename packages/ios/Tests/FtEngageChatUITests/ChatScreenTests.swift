#if os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import FtEngage
@testable import FtEngageChatUI

private final class Store: EngageStorage, @unchecked Sendable {
    var v: [String: String] = [:]
    func get(_ key: String) -> String? { v[key] }
    func set(_ key: String, _ value: String?) { v[key] = value }
}

private final class Server: ChatHttp, @unchecked Sendable {
    var ended = false

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        if url.path == "/v1/chat/end" { ended = true }
        let now = Date()
        func at(_ m: Double) -> String { ChatMessage.iso.string(from: now.addingTimeInterval(-m * 60)) }
        let conv: [String: Any] = ["id": "c1", "state": ended ? "ended" : "agent", "agentName": "Ada", "lastSeq": 7, "customerReadSeq": 7, "agentReadSeq": 6, "customerDeliveredSeq": 7, "endedBy": ended ? "customer" : NSNull()]
        let wave = (0..<48).map { 10 + abs(($0 * 37) % 90) }
        var messages: [[String: Any]] = [
            ["id": "m1", "seq": 1, "kind": "text", "author": "customer", "body": "Hi, my transfer to GTBank failed but I was debited", "at": at(14)],
            ["id": "m2", "seq": 2, "kind": "text", "author": "bot", "body": "Sorry about that. Let me get someone from the team for you.", "at": at(13)],
            ["id": "m3", "seq": 3, "kind": "system", "author": "system", "body": "", "meta": ["event": "joined", "name": "Ada"], "at": at(12)],
            ["id": "m4", "seq": 4, "kind": "text", "author": "agent", "authorName": "Ada", "body": "Hello! I can see the transfer. Can you confirm the amount?", "at": at(11)],
            ["id": "m5", "seq": 5, "kind": "text", "author": "customer", "body": "₦25,000. My card is •••• 1111", "masked": true, "replyTo": "m4", "at": at(9)],
            ["id": "m6", "seq": 6, "kind": "voice", "author": "customer", "body": "", "attachment": ["key": "k", "mime": "audio/mp4", "durationMs": 14000, "waveform": wave], "at": at(8)],
            ["id": "m7", "seq": 7, "kind": "system", "author": "system", "body": "", "meta": ["event": "screenshot", "by": "customer"], "at": at(6)],
        ]
        if ended { messages.append(["id": "m8", "seq": 8, "kind": "system", "author": "system", "body": "", "meta": ["event": "ended", "by": "customer"], "at": at(1)]) }
        switch url.path {
        case "/v1/chat/session":
            return (200, try JSONSerialization.data(withJSONObject: ["token": "t", "expiresAt": ChatMessage.iso.string(from: now.addingTimeInterval(3600)), "state": "trial", "theme": ["teamName": "Acme Support", "accent": "#0E7C66"], "options": [:], "conversations": [conv]]))
        default:
            return (200, try JSONSerialization.data(withJSONObject: ["conversation": conv, "messages": messages]))
        }
    }

    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
}

@available(iOS 16.0, *)
@MainActor
final class ChatScreenTests: XCTestCase {
    private func render(_ name: String, ended: Bool, dark: Bool, typing: Bool) async throws {
        let server = Server()
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: Store(), http: server)
        defer { chat.dispose() }
        if ended { await chat.end() }
        if typing { chat.onEvent(["type": "typing", "on": true, "name": "Ada"], try JSONSerialization.data(withJSONObject: ["type": "typing", "on": true, "name": "Ada"])) }
        XCTAssertEqual(chat.snapshot.messages.count, 7)
        XCTAssertEqual(chat.snapshot.conversation?.ended, ended)
        let host = UIHostingController(rootView: EngageChatView(chat: chat).environment(\.colorScheme, dark ? .dark : .light))
        host.overrideUserInterfaceStyle = dark ? .dark : .light
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = host
        window.makeKeyAndVisible()
        for _ in 0..<20 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { ctx in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) { window.layer.render(in: ctx.cgContext) }
        }
        if let dir = ProcessInfo.processInfo.environment["SHOTS"] {
            try image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        window.isHidden = true
    }

    func testOpenChatLight() async throws { try await render("ios_chat_light", ended: false, dark: false, typing: true) }
    func testOpenChatDark() async throws { try await render("ios_chat_dark", ended: false, dark: true, typing: false) }
    func testEndedChatIsLocked() async throws { try await render("ios_chat_ended", ended: true, dark: false, typing: false) }
}
#endif
