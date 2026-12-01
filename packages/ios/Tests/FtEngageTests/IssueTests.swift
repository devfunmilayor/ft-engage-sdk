import XCTest
@testable import FtEngage

final class IssueTests: XCTestCase {
    private func make(_ t: FakeTransport, _ s: MemoryStorage = MemoryStorage()) throws -> FtEngage {
        try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: s, transport: t, now: { Date(timeIntervalSince1970: 1_796_000_000) })
    }

    func testAFailedSignInIsReportedAtOnceAndMasked() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        let delivered = try await engage.reportIssue(
            .signInFailed, code: "wrong_credentials", message: "No account for ada@example.com", screen: "SignInViewController",
            httpStatus: 401, requestId: "req_7f3a91", attemptedEmail: " ADA@example.com", attemptedPhone: "+234 801 234 5678", props: ["method": "email"]
        )
        XCTAssertTrue(delivered)
        let body = try XCTUnwrap(t.sent.first { $0.path == "/v1/issues" }?.body)
        XCTAssertEqual(body["kind"] as? String, "sign_in_failed")
        XCTAssertEqual(body["message"] as? String, "No account for •••@•••")
        XCTAssertEqual(body["attemptedEmail"] as? String, "ada@example.com")
        XCTAssertEqual(body["attemptedPhone"] as? String, "+2348012345678")
        XCTAssertEqual(body["httpStatus"] as? Int, 401)
        XCTAssertNotNil((body["issueId"] as? String)?.range(of: "^iss_[a-z0-9]{24}$", options: .regularExpression))
    }

    func testSecretsAreRefusedAndBadContactsLeftOut() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        do {
            _ = try await engage.reportIssue(.signInFailed, props: ["password": "x"])
            XCTFail("a password property must be refused")
        } catch IssueError.blockedProperty(let key) {
            XCTAssertEqual(key, "password")
        }
        _ = try await engage.reportIssue(.signInFailed, attemptedEmail: "nope", attemptedPhone: "0801")
        let body = try XCTUnwrap(t.sent.first { $0.path == "/v1/issues" }?.body)
        XCTAssertNil(body["attemptedEmail"])
        XCTAssertNil(body["attemptedPhone"])
    }

    func testAnUnsentIssueSurvivesARestartAndIsSentOnce() async throws {
        let s = MemoryStorage()
        let offline = FakeTransport()
        offline.status = 503
        let engage = try make(offline, s)
        let delivered = try await engage.reportIssue(.paymentFailed, code: "network")
        XCTAssertFalse(delivered)
        let t = FakeTransport()
        let restarted = try make(t, s)
        await restarted.flush(force: true)
        await restarted.flush(force: true)
        XCTAssertEqual(t.sent.filter { $0.path == "/v1/issues" }.count, 1)
    }
}
