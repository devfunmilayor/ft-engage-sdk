#if canImport(UIKit)
import UIKit
import XCTest
@testable import FtEngage

@MainActor
final class MaskingUIKitTests: XCTestCase {
    private func covered(_ rects: [CGRect], _ view: UIView, in window: UIWindow) -> Bool {
        let frame = view.convert(view.bounds, to: window)
        return rects.contains { $0.insetBy(dx: -1, dy: -1).contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }

    func testInputsSensitiveViewsAndPersonalDataAreCoveredPlainWordsAreNot() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let plain = UILabel(frame: CGRect(x: 20, y: 60, width: 300, height: 30))
        plain.text = "Welcome back"
        let password = UITextField(frame: CGRect(x: 20, y: 110, width: 300, height: 44))
        password.isSecureTextEntry = true
        password.text = "hunter2"
        let email = UILabel(frame: CGRect(x: 20, y: 170, width: 300, height: 30))
        email.text = "Signed in as ada@example.com"
        let card = UIView(frame: CGRect(x: 20, y: 220, width: 300, height: 80))
        card.engageSensitive = true
        let inside = UILabel(frame: CGRect(x: 10, y: 10, width: 200, height: 30))
        inside.text = "Nothing personal"
        card.addSubview(inside)
        let notes = UITextView(frame: CGRect(x: 20, y: 320, width: 300, height: 80))
        notes.isEditable = true
        for v in [plain, password, email, card, notes] { window.addSubview(v) }
        let masks = maskRects(in: window, level: .inputs)
        XCTAssertTrue(covered(masks, password, in: window))
        XCTAssertTrue(covered(masks, email, in: window))
        XCTAssertTrue(covered(masks, card, in: window))
        XCTAssertTrue(covered(masks, notes, in: window))
        XCTAssertFalse(covered(masks, plain, in: window))
        XCTAssertTrue(covered(maskRects(in: window, level: .text), plain, in: window))
        let seen = maskRects(in: window, level: .sensitive)
        XCTAssertFalse(covered(seen, plain, in: window))
        XCTAssertTrue(covered(seen, password, in: window))
        XCTAssertTrue(covered(seen, email, in: window))
        XCTAssertTrue(covered(seen, card, in: window))
        plain.isHidden = true
        XCTAssertFalse(covered(maskRects(in: window, level: .text), plain, in: window), "hidden views are not on screen")
    }

    func testOnlySensitiveValuesAreCovered() {
        XCTAssertTrue(sensitiveSpans("Balance ₦250,000.00 on 2026-12-23").isEmpty)
        XCTAssertEqual(sensitiveSpans("BVN 22345678901").count, 1)
        XCTAssertTrue(hideField(value: "1234", label: "Transaction PIN"))
        XCTAssertFalse(hideField(value: "Ada", label: "First name"))
    }

    private func picture(_ lines: [String]) -> CGImage {
        let size = CGSize(width: 360, height: 220)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            for (i, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 16, y: 20 + i * 60), withAttributes: [.font: UIFont.systemFont(ofSize: 24), .foregroundColor: UIColor.black])
            }
        }.cgImage!
    }

    func testTextDrawnOutsideUIKitIsReadAndPersonalDataIsBoxed() {
        let boxes = FrameCapture.textToHide(in: picture(["Welcome back", "ada@example.com", "Account 0123456789"]), level: .inputs)
        XCTAssertNotNil(boxes, "recognition ran")
        XCTAssertEqual(boxes?.count, 2, "the email and the account number, not the greeting")
        XCTAssertEqual(FrameCapture.textToHide(in: picture(["Welcome back"]), level: .inputs)?.count, 0)
        XCTAssertEqual(FrameCapture.textToHide(in: picture(["Welcome back"]), level: .text)?.count, 1)
    }
}
#endif
