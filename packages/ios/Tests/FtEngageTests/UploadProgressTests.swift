import Foundation
import XCTest
@testable import FtEngage

private struct CountingHttp: ChatHttp {
    let server = FakeChatServer()

    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        try await server.send(method, url, headers: headers, body: body)
    }

    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }

    func put(_ url: URL, headers: [String: String], body: Data, onSent: @escaping @Sendable (Int) -> Void) async throws -> Int {
        onSent(body.count / 2)
        try await Task.sleep(nanoseconds: 100_000_000)
        return 200
    }
}

@MainActor
final class UploadProgressTests: XCTestCase {
    func testAnUploadSaysHowFarItHasGotAndStopsOnceSent() async throws {
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: MemoryStorage(), http: CountingHttp())
        defer { chat.dispose() }
        chat.sendMedia("image", bytes: Data([1, 2, 3, 4]), type: "image/jpeg", extra: ChatAttachment(mime: "image/jpeg"))
        var seen: Int?
        for _ in 0..<100 where seen == nil {
            try await Task.sleep(nanoseconds: 5_000_000)
            seen = chat.snapshot.upload?.percent
        }
        XCTAssertEqual(seen, 50)
        for _ in 0..<200 where chat.snapshot.messages.last?.pending == true { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertNil(chat.snapshot.upload)
    }
}
