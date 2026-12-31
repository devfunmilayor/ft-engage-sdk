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
        let sent = content.normalised().props.values.map { "\($0)" }.joined(separator: " ")
        for secret in ["Chinedu", "Adeola", "Odeku", "Victoria", "Ifeanyi", "Folasade", "Emeka", "Aisha"] {
            XCTAssertFalse(sent.contains(secret), sent)
        }
        XCTAssertTrue(sent.contains("Delivery today") && sent.contains("Continue"), sent)
    }
}
