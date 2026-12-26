#if canImport(UIKit)
import UIKit
import XCTest
@testable import FtEngage

@MainActor
final class SkeletonTests: XCTestCase {
    private func screen(_ secret: String, _ amount: String) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        window.backgroundColor = .white
        let password = UITextField(frame: CGRect(x: 20, y: 40, width: 300, height: 44))
        password.isSecureTextEntry = true
        password.text = secret
        let balance = UILabel(frame: CGRect(x: 20, y: 120, width: 300, height: 30))
        balance.text = "₦" + amount
        window.addSubview(password)
        window.addSubview(balance)
        return window
    }

    private func paint(_ window: UIWindow, showAmounts: Bool = false) throws -> (UIImage, [MaskShape]) {
        let raw = UIGraphicsImageRenderer(bounds: window.bounds).image { window.layer.render(in: $0.cgContext) }
        let painted = try XCTUnwrap(paintSkeletons(raw, maskAreas(in: window, level: .sensitive, showAmounts: showAmounts), scale: raw.scale))
        return (painted.image, painted.shapes)
    }

    func testThePictureDoesNotDependOnTheHiddenValues() throws {
        let one = try paint(screen("1234", "250,000.00"))
        let two = try paint(screen("987654321", "9,875,000.55"))
        XCTAssertEqual(one.0.pngData(), two.0.pngData())
        XCTAssertEqual(one.1, two.1)
        XCTAssertEqual(one.1.map(\.kind), [.field, .amount])
        XCTAssertEqual(try paint(screen("1234", "250,000.00"), showAmounts: true).1.map(\.kind), [.field])
    }
}
#endif
