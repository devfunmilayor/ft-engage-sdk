import XCTest
@testable import FtEngage

final class MaskingConformanceTests: XCTestCase {
    func testMaskingIsTheSameOnEveryPlatform() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/masking.json")
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for c in fixture["cases"] as! [[String: Any]] {
            let input = c["in"] as! String
            XCTAssertEqual(redactText(input, max: c["max"] as? Int ?? 120), c["out"] as? String, input)
        }
    }

    func testTheCoveredPartsAreTheSameOnEveryPlatform() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/sensitive_spans.json")
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for c in fixture["cases"] as! [[String: Any]] {
            let input = c["in"] as! String
            XCTAssertEqual(sensitiveSpans(input).map { String(input[$0]) }, c["covered"] as? [String], input)
        }
    }
}
