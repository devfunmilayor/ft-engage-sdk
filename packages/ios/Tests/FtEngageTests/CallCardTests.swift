import XCTest
@testable import FtEngage

final class CallCardTests: XCTestCase {
    private func call(_ status: String, _ by: String, _ reason: String) throws -> ChatMeta {
        let json = ["event": "call", "by": by, "callStatus": status, "callReason": reason]
        return try JSONDecoder().decode(ChatMeta.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testReadsFromTheCustomerSide() throws {
        XCTAssertEqual(try call("ended", "agent", "completed").callTitle, "Voice call")
        XCTAssertEqual(try call("missed", "agent", "no_answer").callTitle, "Missed call")
        XCTAssertEqual(try call("missed", "customer", "no_answer").callTitle, "Call not answered")
        XCTAssertEqual(try call("missed", "customer", "cancelled").callTitle, "Call cancelled")
        XCTAssertEqual(try call("missed", "agent", "declined").callTitle, "Call declined")
        XCTAssertTrue(try call("missed", "agent", "no_answer").callAlert)
        XCTAssertFalse(try call("missed", "agent", "declined").callAlert)
    }
}
