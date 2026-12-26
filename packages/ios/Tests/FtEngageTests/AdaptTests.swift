import XCTest
@testable import FtEngage

final class AdaptTests: XCTestCase {
    private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/adapt")

    private func scheme(_ raw: Any?) -> EngageScheme {
        let j = raw as? [String: Any] ?? [:]
        return EngageScheme(
            surface: j["surface"] as? String, onSurface: j["onSurface"] as? String, onSurfaceMuted: j["onSurfaceMuted"] as? String,
            outline: j["outline"] as? String, primary: j["primary"] as? String, onPrimary: j["onPrimary"] as? String
        )
    }

    private func shape(_ raw: Any?) -> EngageShape {
        let j = raw as? [String: Any] ?? [:]
        func n(_ k: String) -> Double? { (j[k] as? NSNumber)?.doubleValue }
        return EngageShape(card: n("card"), button: n("button"), buttonHeight: n("buttonHeight"), font: j["font"] as? String, headingFont: j["headingFont"] as? String, baseSize: n("baseSize"), space: n("space"))
    }

    private func env(_ j: [String: Any]) -> EngageLookEnv {
        var env = EngageLookEnv(width: (j["width"] as! NSNumber).doubleValue, height: (j["height"] as! NSNumber).doubleValue)
        env.dark = j["dark"] as? Bool ?? false
        env.highContrast = j["highContrast"] as? Bool ?? false
        env.forcedColors = j["forcedColors"] as? Bool ?? false
        env.reducedMotion = j["reducedMotion"] as? Bool ?? false
        env.rtl = j["rtl"] as? Bool ?? false
        env.textScale = (j["textScale"] as? NSNumber)?.doubleValue ?? 1
        let mapped = j["mapped"] as? [String: Any] ?? [:]
        let auto = j["auto"] as? [String: Any] ?? [:]
        env.mappedLight = scheme(mapped["light"])
        env.mappedDark = scheme(mapped["dark"])
        env.mapped = shape(mapped)
        env.auto = scheme(auto["colors"])
        env.autoShape = shape(auto)
        env.system = scheme(j["system"])
        return env
    }

    /// The look as the fixtures write it.
    private func json(_ look: EngageLook) -> [String: Any] {
        let c = look.colors, f = look.frame
        return [
            "colors": ["surface": c.surface, "onSurface": c.onSurface, "muted": c.muted, "outline": c.outline, "primary": c.primary, "onPrimary": c.onPrimary, "accentText": c.accentText],
            "primaryOutline": look.primaryOutline,
            "shape": ["card": look.cardRadius, "button": look.buttonRadius, "buttonHeight": look.buttonHeight],
            "font": ["family": look.font as Any? ?? NSNull(), "heading": look.headingFont as Any? ?? NSNull(), "baseSize": look.baseSize],
            "space": look.space,
            "frame": [
                "window": f.window.rawValue, "short": f.short, "presentation": f.presentation.rawValue, "width": f.width, "place": f.place.rawValue,
                "imageBeside": f.imageBeside, "maxLines": f.maxLines as Any? ?? NSNull(), "stackButtons": f.stackButtons,
            ],
            "pages": look.pages.map { page in
                [
                    "rows": page.rows.map { ["blocks": $0.blocks, "stacked": $0.stacked] as [String: Any] },
                    "aligns": page.aligns.map { $0?.rawValue as Any? ?? NSNull() },
                ] as [String: Any]
            },
            "motion": look.motion, "dir": look.rtl ? "rtl" : "ltr", "textScale": look.textScale, "dark": look.dark,
        ]
    }

    func testEveryFixtureResolvesAsItSays() throws {
        let files = try FileManager.default.contentsOfDirectory(at: fixtures, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertGreaterThanOrEqual(files.count, 36)
        for file in files {
            let j = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
            let name = file.deletingPathExtension().lastPathComponent
            let design = try XCTUnwrap(InAppDesign.parse(j["design"]), name)
            let look = resolveLook(design, env(j["env"] as! [String: Any]))
            if j["look"] is NSNull {
                XCTAssertNil(look, name)
                continue
            }
            let got = json(try XCTUnwrap(look, name)) as NSDictionary
            let want = j["look"] as! NSDictionary
            XCTAssertTrue(got.isEqual(want), "\(name): \(got)\nwanted \(want)")
        }
    }

    func testTheNewFieldsAreReadAndHalfADarkPairIsDropped() throws {
        let design = try XCTUnwrap(InAppDesign.parse([
            "layout": "modal", "adapt": 1,
            "style": ["dark": ["background": "#000000", "accent": "#112233", "buttonText": "#FFFFFF"]],
            "pages": [["blocks": [
                ["type": "text", "text": "a", "align": "justify", "row": 2],
                ["type": "heading", "text": "b", "align": "justify", "row": 13],
                ["type": "nope"],
                ["type": "divider", "align": "end", "row": true],
            ]]],
        ]))
        XCTAssertEqual(design.adapt, 1)
        XCTAssertEqual(design.style.dark, InAppDarkColors(accent: "#112233", buttonText: "#FFFFFF"))
        XCTAssertEqual(design.blockLayouts, [[InAppBlockLayout(align: .justify, row: 2), InAppBlockLayout(), InAppBlockLayout(align: .end)]])
        XCTAssertNil(InAppDesign.parse(["layout": "modal", "adapt": true, "pages": [["blocks": [["type": "divider"]]]]])?.adapt)
    }
}
