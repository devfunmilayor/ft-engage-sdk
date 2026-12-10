#if os(iOS)
import UIKit
import XCTest
@testable import FtEngage

@MainActor
final class InAppRenderTests: XCTestCase {
    private final class Log: @unchecked Sendable {
        var events: [(String, [String: String])] = []
        func names() -> [String] { events.map(\.0) }
    }

    private let contracts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures")
    private var shots: URL {
        let dir = ProcessInfo.processInfo.environment["SHOTS"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ftengage_inapp")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func design(_ name: String) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: contracts.appendingPathComponent("valid/\(name).json"))) as! [String: Any]
    }

    private func picture() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 800, height: 450)).image { ctx in
            let colors = [UIColor(red: 0.05, green: 0.49, blue: 0.4, alpha: 1).cgColor, UIColor(red: 0.95, green: 0.7, blue: 0.2, alpha: 1).cgColor]
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 800, y: 450), options: [])
        }
    }

    private struct TestMessage { let raw: [String: Any] }

    private struct Scene {
        let window: UIWindow
        let engine: InAppEngine
        let engage: FtEngage
        let log: Log
    }

    private func scene(dark: Bool = false) throws -> Scene {
        for url in ["https://cdn.example.com/a.png", "https://cdn.example.com/hero.png"] { InAppImages.prime(URL(string: url)!, picture()) }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let root = UIViewController()
        root.view.backgroundColor = UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1)
        window.rootViewController = root
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.makeKeyAndVisible()
        let log = Log()
        let clock = Clock()
        let engine = InAppEngine(storage: MemoryStorage(), now: { clock.date }, deliver: { $0() })
        engine.bind(report: { log.events.append(($0, $1)) }, fetch: { nil })
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!), storage: MemoryStorage(), transport: FakeTransport(), now: { clock.date })
        return Scene(window: window, engine: engine, engage: engage, log: log)
    }

    private func message(_ design: [String: Any]?, plain: [String: Any] = [:]) -> TestMessage {
        var m: [String: Any] = ["id": "msg1", "trigger": ["event": "x"], "layout": "modal", "title": "Meet Gold", "body": "No fees for a year.", "delaySeconds": 0, "maxShows": 3, "minHoursBetween": 0]
        if let design { m["design"] = design }
        return TestMessage(raw: m.merging(plain) { $1 })
    }

    private func show(_ m: TestMessage, in s: Scene, onAction: EngageActionHandler? = nil, open: (@MainActor (URL) -> Void)? = nil) async {
        let body = String(data: try! JSONSerialization.data(withJSONObject: ["messages": [m.raw]]), encoding: .utf8)!
        s.engine.bind(report: { s.log.events.append(($0, $1)) }, fetch: { body })
        await s.engine.refresh(force: true)
        s.engine.subscribe { message in
            Task { @MainActor in FtEngageInApp.present(message, engage: s.engage, engine: s.engine, style: InAppStyle(), open: open, onAction: onAction, onCustom: nil, window: s.window) }
        }
        s.engine.onEvent("x", screen: nil)
        await settle()
    }

    private func settle(_ seconds: Double = 0.6) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func snapshot(_ window: UIWindow) -> UIImage {
        UIGraphicsImageRenderer(bounds: window.bounds).image { ctx in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) { window.layer.render(in: ctx.cgContext) }
        }
    }

    private func differs(_ a: UIImage, _ b: UIImage) -> Double {
        func pixels(_ i: UIImage) -> [UInt8] {
            let w = 64, h = 128
            var data = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(i.cgImage!, in: CGRect(x: 0, y: 0, width: w, height: h))
            return data
        }
        let (p, q) = (pixels(a), pixels(b))
        var changed = 0
        for i in stride(from: 0, to: p.count, by: 4) where abs(Int(p[i]) - Int(q[i])) + abs(Int(p[i + 1]) - Int(q[i + 1])) + abs(Int(p[i + 2]) - Int(q[i + 2])) > 30 { changed += 1 }
        return Double(changed) / Double(p.count / 4)
    }

    private func buttons(_ root: UIView) -> [UIButton] {
        (root as? UIButton).map { [$0] } ?? [] + root.subviews.flatMap { buttons($0) }
    }

    private func find<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        (root as? T).map { [$0] } ?? [] + root.subviews.flatMap { find(type, in: $0) }
    }

    private func button(_ title: String, in root: UIView) -> UIButton? {
        buttons(root).first { $0.title(for: .normal) == title || $0.accessibilityLabel == title }
    }

    private func render(_ name: String, _ design: [String: Any]?, dark: Bool = false, plain: [String: Any] = [:]) async throws {
        let s = try scene(dark: dark)
        let before = snapshot(s.window)
        await show(message(design, plain: plain), in: s)
        let overlay = try XCTUnwrap(FtEngageInApp.overlay, "\(name): a message is on screen")
        XCTAssertGreaterThan(overlay.frame.width, 0)
        let after = snapshot(s.window)
        XCTAssertGreaterThan(differs(before, after), 0.04, "\(name): not blank")
        try after.pngData()?.write(to: shots.appendingPathComponent("ios_inapp_\(name).png"))
        XCTAssertEqual(s.log.names(), ["inapp.shown"], "\(name): drawing is one showing and nothing else")
        s.window.isHidden = true
    }

    func testEveryLayoutDrawsInLightAndDark() async throws {
        for (name, fixture) in [("modal", "inappdesign_modal"), ("carousel", "inappdesign_carousel"), ("image_hotspots", "inappdesign_image_hotspots"), ("banner", "inappdesign_banner")] {
            try await render("\(name)_light", try design(fixture))
            try await render("\(name)_dark", try design(fixture), dark: true)
        }
        var sheet = try design("inappdesign_modal"); sheet["layout"] = "sheet"
        try await render("sheet_light", sheet)
        try await render("sheet_dark", sheet, dark: true)
        var full = try design("inappdesign_modal"); full["layout"] = "fullscreen"
        try await render("fullscreen_light", full)
        try await render("fullscreen_dark", full, dark: true)
        try await render("custom_fallback", try design("inappdesign_custom"))
        try await render("plain_card", nil)
        try await render("plain_banner", nil, plain: ["layout": "banner", "buttonLabel": "Go", "actionUrl": "https://example.com"])
    }

    func testButtonsRunTheirActionsInOrderAndCountOneClick() async throws {
        let s = try scene()
        var offered: [EngageAction] = []
        await show(message(try design("inappdesign_modal")), in: s) { action in
            offered.append(action)
            return true
        }
        let overlay = try XCTUnwrap(FtEngageInApp.overlay)
        try XCTUnwrap(button("Get it", in: overlay)).sendActions(for: .touchUpInside)
        XCTAssertEqual(offered, [.openScreen(route: "/cards/:id", params: ["id": "gold"])])
        XCTAssertEqual(s.log.names(), ["inapp.shown", "gold.tapped", "inapp.clicked"])
        XCTAssertEqual(s.log.events[1].1, ["message": "msg1"])
        await settle()
        XCTAssertNil(FtEngageInApp.overlay?.superview, "going to a screen closes the message")
        s.window.isHidden = true
    }

    func testClosingAndTappingOutsideAreDismissals() async throws {
        let s = try scene()
        await show(message(try design("inappdesign_modal")), in: s)
        try XCTUnwrap(button("Close", in: try XCTUnwrap(FtEngageInApp.overlay))).sendActions(for: .touchUpInside)
        XCTAssertEqual(s.log.names(), ["inapp.shown", "inapp.dismissed"])
        await settle()
        XCTAssertNil(FtEngageInApp.overlay?.superview)
        let again = try scene()
        await show(message(try design("inappdesign_modal")), in: again)
        try XCTUnwrap(button("Not now", in: try XCTUnwrap(FtEngageInApp.overlay))).sendActions(for: .touchUpInside)
        XCTAssertEqual(again.log.names(), ["inapp.shown", "inapp.dismissed"], "a close button is a dismissal, not a click")
        s.window.isHidden = true
        again.window.isHidden = true
    }

    func testCarouselPagesTurnWithTheNextButtonAndRatingsCodesAndCopyWork() async throws {
        let s = try scene()
        await show(message(try design("inappdesign_carousel")), in: s)
        let overlay = try XCTUnwrap(FtEngageInApp.overlay)
        XCTAssertEqual(overlay.dots.numberOfPages, 3)
        try XCTUnwrap(button("Next", in: overlay)).sendActions(for: .touchUpInside)
        await settle()
        XCTAssertEqual(overlay.dots.currentPage, 2, "the page action is absolute, counting from 0")
        XCTAssertEqual(overlay.pager.contentOffset.x, overlay.pager.bounds.width * 2, accuracy: 1)
        XCTAssertEqual(s.log.names(), ["inapp.shown"], "turning a page is not a click")

        try XCTUnwrap(button("3 out of 5", in: overlay)).sendActions(for: .touchUpInside)
        XCTAssertEqual(s.log.events.map(\.0), ["inapp.shown", "nps.rated", "inapp.clicked"])
        XCTAssertEqual(s.log.events[1].1, ["message": "msg1", "value": "3"])
        XCTAssertNotNil(FtEngageInApp.overlay?.superview, "rating keeps the message open")

        var copied: [String] = []
        InAppRunner.clipboard = { copied.append($0) }
        defer { InAppRunner.clipboard = { UIPasteboard.general.string = $0 } }
        try XCTUnwrap(button("Use code GOLD25", in: overlay)).sendActions(for: .touchUpInside)
        XCTAssertEqual(copied, ["GOLD25"])
        XCTAssertEqual(s.log.names().filter { $0 == "inapp.clicked" }.count, 1, "one click however many things were used")
        try XCTUnwrap(button("Done", in: overlay)).sendActions(for: .touchUpInside)
        await settle()
        XCTAssertNil(FtEngageInApp.overlay?.superview)
        XCTAssertEqual(s.log.names().filter { $0 == "inapp.dismissed" }.count, 0, "closing after a click is not a dismissal")
        s.window.isHidden = true
    }

    func testHotspotsAndPushPermissionGoToTheHandler() async throws {
        let s = try scene()
        var offered: [EngageAction] = []
        await show(message(try design("inappdesign_image_hotspots")), in: s) { offered.append($0); return true }
        let overlay = try XCTUnwrap(FtEngageInApp.overlay)
        let spots = buttons(overlay).filter { $0.accessibilityLabel == "Shop now" || $0.accessibilityLabel == "Open" }
        XCTAssertEqual(spots.count, 2)
        XCTAssertGreaterThan(spots[0].frame.width, 0)
        spots[1].sendActions(for: .touchUpInside)
        XCTAssertEqual(offered, [.pushPermission])
        s.window.isHidden = true
    }

    func testUnsafeLinksAreNeverOpenedAndLegacyOpenStillWorks() async throws {
        let s = try scene()
        var opened: [URL] = []
        let bad: [String: Any] = ["layout": "modal", "pages": [["blocks": [["type": "button", "label": "Bad", "actions": [["type": "openUrl", "url": "javascript:alert(1)"]]]]]]]
        await show(message(bad), in: s, open: { opened.append($0) })
        try XCTUnwrap(button("Bad", in: try XCTUnwrap(FtEngageInApp.overlay))).sendActions(for: .touchUpInside)
        XCTAssertEqual(opened, [])
        let good: [String: Any] = ["layout": "modal", "pages": [["blocks": [["type": "button", "label": "Good", "actions": [["type": "deepLink", "url": "myapp://topup"]]]]]]]
        let t = try scene()
        await show(message(good), in: t, open: { opened.append($0) })
        try XCTUnwrap(button("Good", in: try XCTUnwrap(FtEngageInApp.overlay))).sendActions(for: .touchUpInside)
        XCTAssertEqual(opened, [URL(string: "myapp://topup")!], "the older open: handler still gets links the app did not handle")
        s.window.isHidden = true
        t.window.isHidden = true
    }

    func testAPlainCardsButtonAlwaysCountsAsAClickAndCloses() async throws {
        let s = try scene()
        await show(message(nil, plain: ["buttonLabel": "Got it"]), in: s)
        try XCTUnwrap(button("Got it", in: try XCTUnwrap(FtEngageInApp.overlay))).sendActions(for: .touchUpInside)
        XCTAssertEqual(s.log.names(), ["inapp.shown", "inapp.clicked"], "no link, still a click")
        await settle()
        XCTAssertNil(FtEngageInApp.overlay?.superview)
        s.window.isHidden = true
    }

    func testCustomMessagesGoToTheAppAndAreCountedWhenItReports() async throws {
        let s = try scene()
        var got: [String: Any]?
        let body = String(data: try JSONSerialization.data(withJSONObject: ["messages": [message(try design("inappdesign_custom")).raw]]), encoding: .utf8)!
        s.engine.bind(report: { s.log.events.append(($0, $1)) }, fetch: { body })
        await s.engine.refresh(force: true)
        s.engine.subscribe { m in Task { @MainActor in FtEngageInApp.present(m, engage: s.engage, engine: s.engine, style: InAppStyle(), open: nil, onAction: nil, onCustom: { got = $0 }, window: s.window) } }
        s.engine.onEvent("x", screen: nil)
        await settle(0.2)
        XCTAssertEqual(got?["kind"] as? String, "survey")
        XCTAssertEqual(s.log.names(), ["inapp.shown"])
        FtEngageInApp.customClicked()
        XCTAssertEqual(s.log.names().last, "inapp.clicked")
        s.window.isHidden = true
    }
}
#endif
