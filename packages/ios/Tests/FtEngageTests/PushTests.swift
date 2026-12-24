import XCTest
@testable import FtEngage

final class PushTests: XCTestCase {
    private func make(_ t: FakeTransport, _ s: MemoryStorage) throws -> FtEngage {
        try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: s, transport: t, now: { Date(timeIntervalSince1970: 1_796_000_000) })
    }

    func testPushStatusAndTokenAreKeptAndSentWithEveryRegistration() async throws {
        let t = FakeTransport()
        let s = MemoryStorage()
        let engage = try make(t, s)
        await engage.setPush(.granted, token: "fcm_token_for_ios_device_0001")
        let first = try XCTUnwrap(t.sent.last { $0.path == "/v1/register" }?.body)
        XCTAssertEqual(first["pushStatus"] as? String, "granted")
        XCTAssertEqual(first["pushToken"] as? String, "fcm_token_for_ios_device_0001")
        let again = FakeTransport()
        let restarted = try make(again, s)
        await restarted.flush(force: true)
        XCTAssertTrue(again.sent.filter { $0.path == "/v1/register" }.isEmpty, "an unchanged registration is not sent again")
        await restarted.forget()
        await restarted.flush(force: true)
        let fresh = try XCTUnwrap(again.sent.last { $0.path == "/v1/register" }?.body)
        XCTAssertEqual(fresh["pushStatus"] as? String, "granted", "a new install keeps the device's push")
        await restarted.setPush(.denied, token: "short")
        let denied = try XCTUnwrap(again.sent.last { $0.path == "/v1/register" }?.body)
        XCTAssertEqual(denied["pushStatus"] as? String, "denied")
        XCTAssertNil(denied["pushToken"])
    }

    func testACallWithoutATokenKeepsItUnlessDeniedAndItIsSentOnlyWhileGranted() async throws {
        let t = FakeTransport()
        let engage = try make(t, MemoryStorage())
        let token = "fcm_token_for_ios_device_0001"
        func register() throws -> [String: Any] { try XCTUnwrap(t.sent.last { $0.path == "/v1/register" }?.body) }
        await engage.setPush(.unknown, token: token)
        XCTAssertNil(try register()["pushToken"])
        await engage.setPush(.granted)
        XCTAssertEqual(try register()["pushToken"] as? String, token)
        await engage.setPush(.granted, token: "short")
        XCTAssertEqual(try register()["pushToken"] as? String, token)
        await engage.setPush(.denied)
        await engage.setPush(.granted)
        XCTAssertNil(try register()["pushToken"])
    }

    func testReceiptsAndOpensAreReportedOnceForOurSendsOnly() async throws {
        let t = FakeTransport()
        let engage = try make(t, MemoryStorage())
        await engage.pushReceived(["stepId": "step_1"])
        await engage.pushOpened(["stepId": "step_1"])
        await engage.pushOpened(["stepId": "step_1"])
        await engage.pushOpened(["stepId": "step_2", "probe": "1"])
        await engage.pushOpened(["other": "x"])
        await engage.flush(force: true)
        XCTAssertEqual(t.named("push.received").map { ($0["props"] as? [String: Any])?["send"] as? String }, ["step_1"])
        XCTAssertEqual(t.named("push.opened").count, 1)
        XCTAssertNil(pushSend(["stepId": String(repeating: "a", count: 65)]))
    }
}
