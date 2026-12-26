#if os(iOS)
import UIKit
import XCTest
import SwiftUI
@testable import FtEngage

@MainActor
final class InAppAdaptiveRenderTests: XCTestCase {
    private final class Log: @unchecked Sendable {
        var events: [(String, [String: String])] = []
        var names: [String] { events.map(\.0) }
    }

    private var shots: URL {
        let dir = ProcessInfo.processInfo.environment["SHOTS"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ftengage_inapp")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func design(_ layout: String, adapt: Bool = true) -> [String: Any] {
        var d: [String: Any] = ["layout": layout, "pages": [["blocks": [
            ["type": "heading", "text": "Pay your bill"],
            ["type": "text", "text": "Due on Friday. Pay now to keep your line open and earn points on every payment.", "align": "start"],
            ["type": "rating", "kind": "stars", "label": "How was it?"],
            ["type": "code", "code": "GOLD25", "label": "Use code"],
            ["type": "button", "label": "Pay", "actions": [["type": "close"]], "row": 1],
            ["type": "button", "label": "Later", "style": "text", "actions": [["type": "close"]], "row": 1],
        ]]]]
        if adapt { d["adapt"] = 1 }
        return d
    }

    private func window(dark: Bool = false, size: CGSize = CGSize(width: 393, height: 852)) -> UIWindow {
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = UIViewController()
        window.rootViewController?.view.backgroundColor = .systemGroupedBackground
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.tintColor = UIColor(red: 0.04, green: 0.48, blue: 0.35, alpha: 1)
        window.makeKeyAndVisible()
        return window
    }

    private func engage(_ log: Log, _ messages: [[String: Any]]) async throws -> (FtEngage, InAppEngine) {
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!), storage: MemoryStorage(), transport: FakeTransport())
        let engine = try XCTUnwrap(engage.inApp)
        let body = String(data: try JSONSerialization.data(withJSONObject: ["messages": messages]), encoding: .utf8)!
        engine.bind(report: { log.events.append(($0, $1)) }, fetch: { body })
        await engine.refresh(force: true)
        return (engage, engine)
    }

    private func settle(_ seconds: Double = 0.6) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func save(_ window: UIWindow, _ name: String) throws {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { ctx in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) { window.layer.render(in: ctx.cgContext) }
        }
        try image.pngData()?.write(to: shots.appendingPathComponent("ios_adaptive_\(name).png"))
    }

    private func all<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        ((root as? T).map { [$0] } ?? []) + root.subviews.flatMap { all(type, in: $0) }
    }

    private func button(_ title: String, in root: UIView) -> UIButton? {
        all(UIButton.self, in: root).first { $0.title(for: .normal) == title || $0.accessibilityLabel == title }
    }

    private func present(_ layout: String, in window: UIWindow, log: Log, mapped: EngageDesign? = nil) async throws -> InAppAdaptiveOverlay {
        let raw: [String: Any] = ["id": "m1", "trigger": ["event": "x"], "layout": "modal", "title": "t", "body": "b", "design": design(layout)]
        let (engage, engine) = try await engage(log, [raw])
        FtEngageInApp.present(engine.messages[0], engage: engage, engine: engine, style: InAppStyle(), open: nil, onAction: nil, onCustom: nil, window: window, mapped: mapped)
        await settle()
        return try XCTUnwrap(FtEngageInApp.adaptiveOverlay)
    }

    func testEveryLayoutTakesTheWindowsTintAndStaysInsideIt() async throws {
        for layout in ["modal", "sheet", "banner", "fullscreen", "carousel"] {
            for dark in [false, true] {
                let w = window(dark: dark), log = Log()
                let overlay = try await present(layout, in: w, log: log)
                XCTAssertEqual(overlay.look.colors.primary, "#0A7A59", layout)
                XCTAssertEqual(overlay.look.dark, dark)
                XCTAssertTrue(w.bounds.insetBy(dx: -1, dy: -1).contains(overlay.card.frame), "\(layout): \(overlay.card.frame)")
                XCTAssertGreaterThan(overlay.card.frame.height, 100, layout)
                for b in all(UIButton.self, in: overlay.card) where !b.isHidden {
                    XCTAssertGreaterThanOrEqual(b.bounds.height, 44, "\(layout): \(b.title(for: .normal) ?? b.accessibilityLabel ?? "")")
                }
                XCTAssertEqual(log.names, ["inapp.shown"])
                XCTAssertEqual(log.events.first?.1, ["message": "m1"])
                try save(w, "\(layout)_\(dark ? "dark" : "light")")
                overlay.removeFromSuperview()
                w.isHidden = true
            }
        }
    }

    func testAMappingWinsOverTheThemeAndTheCardRedrawsWhenTheModeChanges() async throws {
        let w = window(), log = Log()
        let overlay = try await present("modal", in: w, log: log, mapped: EngageDesign(primary: .red, dark: EngageDesignColors(primary: .yellow), radius: 4))
        XCTAssertEqual(overlay.look.colors.primary, "#FF0000")
        XCTAssertEqual(overlay.look.cardRadius, 4)
        w.overrideUserInterfaceStyle = .dark
        await settle()
        XCTAssertEqual(overlay.look.colors.primary, "#FFFF00")
        XCTAssertNotNil(button("Pay", in: overlay))
        XCTAssertEqual(log.names, ["inapp.shown"], "drawing again is not another showing")
        try XCTUnwrap(button("Close", in: overlay)).sendActions(for: .touchUpInside)
        XCTAssertEqual(log.names, ["inapp.shown", "inapp.dismissed"])
        w.isHidden = true
    }

    func testLargeTextInASmallWindowStacksTheButtonsAndKeepsCloseOnScreen() async throws {
        let w = window(size: CGSize(width: 320, height: 568))
        w.rootViewController!.view.frame = w.bounds
        if #available(iOS 17, *) { w.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraLarge } else { throw XCTSkip("needs iOS 17") }
        let overlay = try await present("modal", in: w, log: Log())
        XCTAssertTrue(overlay.look.frame.stackButtons)
        let pay = try XCTUnwrap(button("Pay", in: overlay)), later = try XCTUnwrap(button("Later", in: overlay))
        XCTAssertLessThan(pay.convert(pay.bounds, to: overlay).maxY, later.convert(later.bounds, to: overlay).minY + 1)
        let close = try XCTUnwrap(button("Close", in: overlay))
        XCTAssertTrue(w.bounds.contains(close.convert(close.bounds, to: w)))
        XCTAssertTrue(w.bounds.insetBy(dx: -1, dy: -1).contains(overlay.card.frame), "\(overlay.card.frame)")
        try save(w, "large_text")
        overlay.removeFromSuperview()
        w.isHidden = true
    }

    func testRightToLeftMirrorsTheCard() async throws {
        let w = window()
        if #available(iOS 17, *) { w.traitOverrides.layoutDirection = .rightToLeft } else { throw XCTSkip("needs iOS 17") }
        let overlay = try await present("modal", in: w, log: Log())
        XCTAssertTrue(overlay.look.rtl)
        let close = try XCTUnwrap(button("Close", in: overlay))
        XCTAssertLessThan(close.convert(close.bounds, to: overlay).midX, overlay.bounds.midX, "close is at the end")
        try save(w, "rtl")
        overlay.removeFromSuperview()
        w.isHidden = true
    }

    func testTheSwiftUISlotTakesTheHeightItsMessageNeeds() async throws {
        let w = window(), log = Log()
        let blocks: [[String: Any]] = [["type": "heading", "text": "Offer"], ["type": "text", "text": "A longer line of words that has to wrap onto a second line in a slot."]]
        let raw: [String: Any] = ["id": "s", "trigger": ["event": "x"], "layout": "modal", "title": "t", "body": "b", "slot": "home_top", "design": ["layout": "banner", "adapt": 1, "pages": [["blocks": blocks]]] as [String: Any]]
        let (engage, engine) = try await engage(log, [raw])
        engine.setSession("s1")
        let host = UIHostingController(rootView: VStack(spacing: 0) { EngageSlot(engage, id: "home_top"); Color.red.frame(height: 40) })
        w.rootViewController = host
        await settle(1.5)
        let slot = try XCTUnwrap(all(EngageSlotView.self, in: host.view).first)
        XCTAssertGreaterThan(slot.bounds.height, 90)
        XCTAssertGreaterThan(slot.bounds.width, 300)
        XCTAssertEqual(log.names, ["inapp.shown"])
        try save(w, "swiftui_slot")
        w.isHidden = true
    }

    func testADesignWithoutAdaptNeverTakesTheNewPath() async throws {
        let w = window(), log = Log()
        let raw: [String: Any] = ["id": "m1", "trigger": ["event": "x"], "layout": "modal", "title": "t", "body": "b", "design": design("modal", adapt: false)]
        let (engage, engine) = try await engage(log, [raw])
        FtEngageInApp.adaptiveOverlay?.removeFromSuperview()
        FtEngageInApp.present(engine.messages[0], engage: engage, engine: engine, style: InAppStyle(), open: nil, onAction: nil, onCustom: nil, window: w)
        XCTAssertNil(FtEngageInApp.adaptiveOverlay?.superview)
        XCTAssertNotNil(FtEngageInApp.overlay?.superview)
        w.isHidden = true
    }

    func testASlotDrawsAtOnceIsCountedWhenSeenAndCollapsesWhenClosed() async throws {
        try await slotDrawsAndCloses(adapt: true)
    }

    func testASlotDrawsADesignSavedWithoutAdaptAsSaved() async throws {
        try await slotDrawsAndCloses(adapt: false)
    }

    private func slotDrawsAndCloses(adapt: Bool) async throws {
        let w = window(), log = Log()
        func slot(_ id: String, _ priority: Int) -> [String: Any] {
            let blocks: [[String: Any]] = [["type": "heading", "text": "Offer \(id)"], ["type": "button", "label": "Open", "actions": [["type": "openScreen", "route": "/offers"]]]]
            var design: [String: Any] = ["layout": "banner", "style": ["background": "#102030", "text": "#FFFFFF"], "pages": [["blocks": blocks]]]
            if adapt { design["adapt"] = 1 }
            return ["id": id, "trigger": ["event": "x"], "layout": "modal", "title": "t", "body": "b", "slot": "home_top", "priority": priority, "design": design]
        }
        let (engage, engine) = try await engage(log, [slot("a", 90), slot("b", 10)])
        engine.setSession("s1")
        let view = EngageSlotView(engage, id: "home_top")
        XCTAssertGreaterThan(view.height(for: 361), 60, "cached content is there before the screen lays out")
        view.translatesAutoresizingMaskIntoConstraints = false
        let root = w.rootViewController!.view!
        root.addSubview(view)
        NSLayoutConstraint.activate([view.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 16), view.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16), view.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16)])
        await settle(1.3)
        XCTAssertEqual(log.names, ["inapp.shown"])
        XCTAssertEqual(log.events[0].1, ["message": "a"])
        XCTAssertEqual(all(InAppAdaptiveCard.self, in: view).count, adapt ? 1 : 0, "adaptive only when the design says so")
        XCTAssertEqual(all(InAppOverlay.self, in: view).count, adapt ? 0 : 1)
        if !adapt {
            let saved = try XCTUnwrap(all(InAppOverlay.self, in: view).first)
            XCTAssertEqual(saved.subviews.first?.backgroundColor, UIColor(engageHex: "#102030"), "the saved colour")
            XCTAssertEqual(saved.subviews.first?.layer.shadowOpacity, 0, "flat in your screen")
        }
        try save(w, adapt ? "slot" : "slot_saved")
        try XCTUnwrap(button("Open", in: view)).sendActions(for: .touchUpInside)
        XCTAssertEqual(log.events.last?.1, ["message": "a", "button": "Open"])
        XCTAssertNotNil(button("Open", in: view), "going to a screen keeps a slot's message")
        try XCTUnwrap(button("Close", in: view)).sendActions(for: .touchUpInside)
        await settle(1.3)
        XCTAssertEqual(log.names, ["inapp.shown", "inapp.clicked", "inapp.shown"], "a tapped message is not also dismissed")
        XCTAssertEqual(log.events.last?.1, ["message": "b"])
        try XCTUnwrap(button("Close", in: view)).sendActions(for: .touchUpInside)
        await settle()
        root.layoutIfNeeded()
        XCTAssertEqual(view.bounds.height, 0, "an empty slot takes no space")
        w.isHidden = true
    }
}
#endif
