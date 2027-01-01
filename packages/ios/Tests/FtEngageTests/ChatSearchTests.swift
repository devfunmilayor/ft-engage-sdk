import XCTest
@testable import FtEngage

final class ChatSearchTests: XCTestCase {
    private func msg(_ body: String, deleted: Bool = false, author: String = "agent") throws -> ChatMessage {
        let json: [String: Any] = ["id": body, "seq": 1, "author": author, "kind": author == "system" ? "system" : "text", "body": body, "deleted": deleted, "at": "2026-12-30T10:00:00.000Z"]
        return try JSONDecoder().decode(ChatMessage.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testFindsWordsInWhatWasSaidAndNothingDeletedOrSystem() throws {
        let all = try [msg("Your Transfer is on its way"), msg("transfer failed", deleted: true), msg("transfer", author: "system"), msg("Thanks")]
        XCTAssertEqual(searchMessages(all, " transfer ").map(\.id), ["Your Transfer is on its way"])
        XCTAssertEqual(searchMessages(all, " "), all)
        XCTAssertEqual(matchRanges("a (b) A (B)", "(b)").count, 2)
    }
}
