#if canImport(UIKit)
import UIKit
import XCTest
@testable import FtEngage

@MainActor
final class SecureZoneTests: XCTestCase {
    private func key(_ digit: String, _ index: Int) -> UIButton {
        let button = UIButton(frame: CGRect(x: (index % 3) * 100, y: (index / 3) * 60, width: 100, height: 60))
        button.setTitle(digit, for: .normal)
        return button
    }

    func testKeysFieldsAndMarkedAreasGiveAZoneAndOtherTouchesDoNot() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = false
        let pad = UIView(frame: CGRect(x: 40, y: 400, width: 300, height: 240))
        for (i, d) in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].enumerated() { pad.addSubview(key(d, i)) }
        window.addSubview(pad)
        let marked = UIView(frame: CGRect(x: 20, y: 100, width: 300, height: 80))
        marked.engageSensitive = true
        let inside = UIButton(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        marked.addSubview(inside)
        window.addSubview(marked)
        XCTAssertEqual(secureZone(at: CGPoint(x: 60, y: 420), in: window, label: "1"), pad.frame)
        XCTAssertEqual(secureZone(at: CGPoint(x: 40, y: 120), in: window, label: "Show"), marked.frame)
        XCTAssertNil(secureZone(at: CGPoint(x: 200, y: 300), in: window, label: nil))
    }

    func testKeyLabelsAreNeverSent() {
        XCTAssertTrue(keyLabel("5"))
        XCTAssertFalse(keyLabel("Continue"))
    }
}
#endif
