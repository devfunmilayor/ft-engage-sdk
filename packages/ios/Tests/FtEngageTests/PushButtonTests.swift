import XCTest
@testable import FtEngage
import FtEngageNotifications

final class PushButtonTests: XCTestCase {
    func testButtonsReadTheSameOnEveryPlatformInTheAppAndTheExtension() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/push_buttons.json")
        let fixture = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for c in try XCTUnwrap(fixture["cases"] as? [[String: Any]]) {
            let name = c["name"] as? String ?? ""
            let data = try XCTUnwrap(c["data"] as? [String: Any])
            let expected = try XCTUnwrap(c["buttons"] as? [[String: Any]])
            let got = pushButtons(data)
            XCTAssertEqual(got.map(\.id), expected.map { $0["id"] as? String ?? "" }, name)
            XCTAssertEqual(got.map(\.label), expected.map { $0["label"] as? String ?? "" }, name)
            XCTAssertEqual(got.map(\.link), expected.map { $0["link"] as? String }, name)
            XCTAssertEqual(FtEngageNotificationButtons.parse(data).map(\.id), got.map(\.id), name)
            for (button, link) in try XCTUnwrap(c["tapped"] as? [String: Any]) {
                XCTAssertEqual(pushTarget(data, button: button), link as? String, "\(name) \(button)")
            }
        }
        let a = FtEngageNotificationButtons.category([("pay", "Pay"), ("later", "Later")])
        XCTAssertEqual(a, FtEngageNotificationButtons.category([("pay", "Pay"), ("later", "Later")]))
        XCTAssertNotEqual(a, FtEngageNotificationButtons.category([("pay", "Pay now")]))
        XCTAssertTrue(a.hasPrefix("ftengage."))
    }

    func testATappedButtonIsReportedAndOpensItsLink() async throws {
        let t = FakeTransport()
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: MemoryStorage(), transport: t, now: { Date(timeIntervalSince1970: 1_796_000_000) })
        let data: [AnyHashable: Any] = ["stepId": "s1", "deepLink": "app://home", "buttons": #"[{"id":"pay","label":"Pay","link":"app://pay"}]"#]
        let link = await engage.pushOpened(data, button: "pay")
        XCTAssertEqual(link, "app://pay")
        await engage.flush(force: true)
        XCTAssertEqual((t.named("push.opened").first?["props"] as? [String: Any])?["button"] as? String, "pay")
    }
}
