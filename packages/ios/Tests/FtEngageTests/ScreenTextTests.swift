import XCTest
@testable import FtEngage

final class ScreenTextTests: XCTestCase {
    func testScreenTextIsTheSameOnEveryPlatform() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/screen_text.json")
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for c in fixture["cases"] as! [[String: Any]] {
            let input = c["in"] as! String
            XCTAssertEqual(screenText(input), c["out"] as? String, input)
        }
    }

    func testALoneNameAndAnAddressNeverLeaveADeliveryScreen() {
        let content = ScreenContent(
            title: "Chinedu",
            texts: ["12 Adeola Odeku Street, Victoria Island", "Delivery today"],
            buttons: ["Pay Ifeanyi", "Continue"],
            fields: [ScreenField(label: "Note for Folasade", filled: true, error: "Emeka cannot receive this")],
            errors: [ScreenError(placement: "field", message: "Emeka cannot receive this", field: "Note for Folasade")],
            dialog: "Send to Aisha?"
        )
        let sent = content.normalised(strict: true).props.values.map { "\($0)" }.joined(separator: " ")
        for secret in ["Chinedu", "Adeola", "Odeku", "Victoria", "Ifeanyi", "Folasade", "Emeka", "Aisha"] {
            XCTAssertFalse(sent.contains(secret), sent)
        }
        XCTAssertTrue(sent.contains("Delivery today") && sent.contains("Continue"), sent)
    }

    private final class Settings: EngageTransport, EngageReader, @unchecked Sendable {
        var status = 200
        var reply = ""
        var events: [[String: Any]] = []
        init(_ status: Int, _ reply: String) { self.status = status; self.reply = reply }
        func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
            if url.path == "/v1/events", let sent = try? JSONSerialization.jsonObject(with: body) as? [String: Any] { events += sent["events"] as? [[String: Any]] ?? [] }
            return 200
        }
        func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
            url.path == "/v1/sdk/settings" ? (status, Data(reply.utf8)) : (404, Data())
        }
        func named(_ name: String) -> [[String: Any]] { events.filter { $0["name"] as? String == name }.compactMap { $0["props"] as? [String: Any] } }
    }

    private func shop(_ t: Settings, _ storage: MemoryStorage) async throws -> FtEngage {
        let config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!)
        let engage = try FtEngage(config: config, storage: storage, transport: t)
        await engage.screen("Delivery")
        await engage.refreshScreenRules()
        return engage
    }

    private let page = ScreenContent(title: "Chinedu", texts: ["12 Adeola Odeku Street"])

    func testTheSettingsReplyIsReadTheSameOnEveryPlatform() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/sdk_settings.json")
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for c in fixture["cases"] as! [[String: Any]] {
            let body = c["body"] as! String
            XCTAssertEqual(readScreenSettings(Data(body.utf8)), c["out"] as? Bool, body)
        }
    }

    func testScreenContentsWaitForTheSettingAndAnUnreadableOneStaysStrict() async throws {
        let t = Settings(500, "")
        let engage = try await shop(t, MemoryStorage())
        await engage.content(page)
        await engage.tap(x: 0.5, y: 0.5, label: "Chinedu")
        await engage.flush(force: true)
        XCTAssertTrue(t.named("screen.changed").isEmpty)
        XCTAssertEqual(t.named("ui.tap").first?["label"] as? String, "•••••••")
    }

    func testWithTheSettingOffScreenTextIsAsBeforeAndItIsKept() async throws {
        let storage = MemoryStorage()
        let t = Settings(200, "{\"strictMasking\":false}")
        let engage = try await shop(t, storage)
        await engage.content(page)
        await engage.flush(force: true)
        XCTAssertEqual(t.named("screen.changed").first?["title"] as? String, "Chinedu")
        XCTAssertEqual(t.named("screen.changed").first?["texts"] as? String, "12 Adeola Odeku Street")
        let offline = Settings(500, "")
        let again = try await shop(offline, storage)
        await again.content(page)
        await again.flush(force: true)
        XCTAssertEqual(offline.named("screen.changed").count, 1)
    }
}

