import XCTest
@testable import FtEngage

final class InAppSizeTests: XCTestCase {
    func testConformance() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/in_app_size.json")
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        for c in cases {
            let name = c["name"] as? String ?? ""
            let w = c["window"] as? [String: Any] ?? [:]
            func v(_ k: String, _ or: Double = 0) -> Double { (w[k] as? NSNumber)?.doubleValue ?? or }
            let got = InAppSize.parse(c["size"])?.resolve(
                layout: c["layout"] as? String ?? "", width: v("width"), height: v("height"), safeTop: v("safeTop"),
                safeBottom: v("safeBottom"), safeLeft: v("safeLeft"), safeRight: v("safeRight"), textScale: v("textScale", 1)
            )
            guard let e = c["expected"] as? [String: Any] else {
                XCTAssertNil(got, name)
                continue
            }
            func int(_ k: String) -> Int? { (e[k] as? NSNumber)?.intValue }
            let want = InAppFrameSize(
                width: int("width"), height: int("height"), maxWidth: int("maxWidth") ?? 0, maxHeight: int("maxHeight") ?? 0,
                margin: int("margin") ?? 0, radius: int("radius"), padding: int("padding"), position: e["position"] as? String,
                fit: e["fit"] as? String, aspect: (e["aspect"] as? NSNumber)?.doubleValue
            )
            XCTAssertEqual(got, want, name)
        }
    }
}
