import XCTest
@testable import FtEngage

final class ConsentIdentityTests: XCTestCase {
    private func make(_ t: FakeTransport, _ s: MemoryStorage = MemoryStorage(), requireConsent: Bool = false) throws -> FtEngage {
        try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!, requireConsent: requireConsent), storage: s, transport: t, now: { Date(timeIntervalSince1970: 1_796_000_000) })
    }

    func testNothingIsCollectedOrSentUntilConsentIsGranted() async throws {
        let t = FakeTransport()
        let s = MemoryStorage()
        let engage = try make(t, s, requireConsent: true)
        await engage.track("app.opened")
        await engage.identify("ada", email: "ada@example.com")
        let issue = try await engage.reportIssue(.appError)
        await engage.flush(force: true)
        XCTAssertFalse(issue)
        XCTAssertTrue(t.sent.isEmpty)
        let pending = await engage.pending
        XCTAssertEqual(pending, 0)
        await engage.setConsent(true)
        await engage.track("app.opened")
        await engage.flush(force: true)
        XCTAssertEqual(t.sent.map(\.path), ["/v1/register", "/v1/events"])
        XCTAssertEqual(s.values["consent"], "granted")
    }

    func testDenyingClearsWhatWaitsAndForgetStartsAgain() async throws {
        let t = FakeTransport()
        t.status = 503
        let s = MemoryStorage()
        let engage = try make(t, s, requireConsent: true)
        await engage.setConsent(true)
        await engage.track("a.one")
        let waiting = await engage.pending
        XCTAssertGreaterThan(waiting, 0)
        await engage.setConsent(false)
        let after = await engage.pending
        XCTAssertEqual(after, 0)
        XCTAssertEqual(s.values["consent"], "denied")
        let before = await engage.installId
        await engage.forget()
        let fresh = await engage.installId
        XCTAssertNotEqual(before, fresh)
        XCTAssertNil(s.values["consent"])
        XCTAssertNil(s.values["user"])
    }

    func testSignedIdentityAndMarketingConsentAreSent() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        let hash = "3b6091dd64799d62421669844771a392cef1f198e280ccf908f29a389b757c6c"
        await engage.identify("user_1001", phone: "+2348012345678", userHash: hash, userHashExpiresAt: 1_798_761_600, marketingConsent: ["email": true, "sms": false, "fax": true])
        let body = try XCTUnwrap(t.sent.first { $0.path == "/v1/identify" }?.body)
        XCTAssertEqual(body["userHash"] as? String, hash)
        XCTAssertEqual(body["userHashExpiresAt"] as? Int, 1_798_761_600)
        XCTAssertEqual(body["phone"] as? String, "+2348012345678")
        XCTAssertEqual(body["consent"] as? [String: String], ["email": "granted", "sms": "denied"])
        await engage.identify("user_1001", userHash: "NOT-A-HASH", userHashExpiresAt: 5)
        let second = try XCTUnwrap(t.sent.last { $0.path == "/v1/identify" }?.body)
        XCTAssertNil(second["userHash"])
        XCTAssertNil(second["userHashExpiresAt"])
    }
}
