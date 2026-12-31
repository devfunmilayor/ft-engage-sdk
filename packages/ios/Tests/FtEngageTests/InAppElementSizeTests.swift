import XCTest
@testable import FtEngage
#if canImport(UIKit)
import UIKit
#endif

final class InAppElementSizeTests: XCTestCase {
    func testConformance() throws {
        let file = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../contracts/fixtures/conformance/in_app_element_size.json").standardizedFileURL
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let name = c["name"] as? String ?? ""
            let got = InAppBlockBox.parse(c["box"])?.resolve(
                type: c["type"] as? String ?? "",
                windowWidth: (c["windowWidth"] as? NSNumber)?.doubleValue ?? 0,
                room: (c["room"] as? NSNumber)?.doubleValue ?? 0,
                textScale: (c["textScale"] as? NSNumber)?.doubleValue ?? 1
            )
            let expected = (c["expected"] as? [String: Any]).map { e in
                InAppElementSize(
                    width: (e["width"] as? NSNumber)?.intValue, height: (e["height"] as? NSNumber)?.intValue,
                    fit: e["fit"] as? String, gap: (e["gap"] as? NSNumber)?.intValue
                )
            }
            XCTAssertEqual(got, expected, name)
        }
    }

#if canImport(UIKit)
    @MainActor func testOnlyTheSizedPartChanges() throws {
        func part(_ title: String) -> UIButton {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            return b
        }
        let sized = part("Buy now"), other = part("Later")
        let block = InAppBlock.button(label: "Buy now", style: .primary, actions: [])
        let box = InAppBlockBox.parse(["phone": ["width": 150, "height": 90]])
        let stack = UIStackView(arrangedSubviews: [InAppSizedBlock.holding(sized, block, box, align: .center), InAppSizedBlock.holding(other, block, nil, align: .center)])
        stack.axis = .vertical
        stack.frame = CGRect(x: 0, y: 0, width: 320, height: 134)
        stack.layoutIfNeeded()
        XCTAssertEqual(sized.bounds.size, CGSize(width: 150, height: 90))
        XCTAssertEqual(other.bounds.size, CGSize(width: 320, height: 44))
        stack.frame.size.width = 120
        stack.setNeedsLayout()
        stack.layoutIfNeeded()
        XCTAssertEqual(sized.bounds.width, 120)
    }
#endif
}
