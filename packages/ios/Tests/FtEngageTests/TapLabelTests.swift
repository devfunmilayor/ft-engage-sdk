#if canImport(UIKit)
import UIKit
import XCTest
@testable import FtEngage

@MainActor final class TapLabelTests: XCTestCase {
    func testWhatWasTypedIsNeverATapLabel() {
        let field = UITextField()
        field.text = "Ngozi"
        field.accessibilityLabel = "Ngozi"
        XCTAssertNil(tapLabel(field))
    }

    func testButtonsAreNamedAndListRowsAreNot() {
        let button = UIButton(type: .system)
        button.setTitle("Send", for: .normal)
        XCTAssertEqual(tapLabel(button), "Send")
        let cell = UITableViewCell()
        cell.accessibilityLabel = "Ngozi"
        XCTAssertNil(tapLabel(cell))
        let inside = UIButton(type: .system)
        inside.setTitle("Ngozi", for: .normal)
        cell.contentView.addSubview(inside)
        XCTAssertNil(tapLabel(inside))
    }
}
#endif
