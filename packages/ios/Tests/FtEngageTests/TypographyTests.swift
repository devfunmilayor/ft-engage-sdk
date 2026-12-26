import XCTest
@testable import FtEngage

final class TypographyTests: XCTestCase {
    func testAFontIsReadPerBlockAndBadPartsAreDropped() {
        let design = InAppDesign.parse([
            "layout": "modal",
            "pages": [["blocks": [
                ["type": "heading", "text": "Hi", "font": ["family": "Inter", "weight": 600, "size": 22]],
                ["type": "divider", "font": ["size": 22]],
                ["type": "text", "text": "x", "font": ["size": 200, "family": "a;b"]],
            ]]],
        ])
        XCTAssertEqual(design?.blockLayout(0, 0).font, InAppFont(family: "Inter", weight: 600, size: 22))
        XCTAssertNil(design?.blockLayout(0, 1).font)
        XCTAssertNil(design?.blockLayout(0, 2).font)
    }

    func testAnInboxMessageCarriesItsFonts() {
        let data = Data(#"{"messages":[{"id":"1","title":"T","style":{"title":{"weight":800}}}]}"#.utf8)
        let message = Inbox.parse(data)?.messages.first
        XCTAssertEqual(message?.titleFont?.weight, 800)
        XCTAssertNil(message?.bodyFont)
    }
}
