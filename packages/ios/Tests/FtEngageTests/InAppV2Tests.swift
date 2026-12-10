import XCTest
@testable import FtEngage

final class InAppV2Tests: XCTestCase {
    private let contracts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures")

    private func fixture(_ kind: String, _ name: String) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: contracts.appendingPathComponent("\(kind)/\(name).json"))) as! [String: Any]
    }

    private func names(_ kind: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: contracts.appendingPathComponent(kind).path).filter { $0.hasPrefix("inappdesign_") }.map { String($0.dropLast(5)) }.sorted()
    }

    func testEveryValidDesignFixtureParses() throws {
        let valid = try names("valid")
        XCTAssertGreaterThanOrEqual(valid.count, 5)
        for name in valid {
            let design = InAppDesign.parse(try fixture("valid", name))
            XCTAssertNotNil(design, name)
        }
        let carousel = try XCTUnwrap(InAppDesign.parse(try fixture("valid", "inappdesign_carousel")))
        XCTAssertEqual(carousel.layout, .carousel)
        XCTAssertEqual(carousel.pages.count, 3)
        XCTAssertEqual(carousel.pages[2].count, 4, "rating, countdown, code and a button")
        let modal = try XCTUnwrap(InAppDesign.parse(try fixture("valid", "inappdesign_modal")))
        XCTAssertEqual(modal.style.radius, 20)
        XCTAssertEqual(modal.style.animation, "pop")
        guard case .button(_, _, let actions) = modal.pages[0][3] else { return XCTFail("a button") }
        XCTAssertEqual(actions, [.track(event: "gold.tapped"), .openScreen(route: "/cards/:id", params: ["id": "gold"])])
        let hot = try XCTUnwrap(InAppDesign.parse(try fixture("valid", "inappdesign_image_hotspots")))
        guard case .image(_, _, let aspect, let spots) = hot.pages[0][0] else { return XCTFail("an image") }
        XCTAssertEqual(aspect, .tall)
        XCTAssertEqual(spots.count, 2)
        XCTAssertEqual(spots[1].actions, [.pushPermission])
        let custom = try XCTUnwrap(InAppDesign.parse(try fixture("valid", "inappdesign_custom")))
        XCTAssertEqual(custom.custom?["kind"] as? String, "survey")
    }

    func testDesignsThatCannotBeDrawnAreDroppedSoTheCardShows() throws {
        for name in ["inappdesign_unknown_action", "inappdesign_unknown_block", "inappdesign_no_pages", "inappdesign_http_image", "inappdesign_button_no_actions", "inappdesign_route_not_absolute"] {
            XCTAssertNil(InAppDesign.parse(try fixture("invalid", name)), name)
        }
        for name in try names("invalid") { _ = InAppDesign.parse(try fixture("invalid", name)) }
        XCTAssertNil(InAppDesign.parse(["layout": "modal", "pages": [["blocks": [["type": "text"]]]]]), "a block missing its text")
        XCTAssertNil(InAppDesign.parse("nope"))
    }

    func testActionsAreReadAndUnsafeLinksAreNeverOpened() {
        XCTAssertEqual(EngageAction.parse(["type": "page", "page": 2]), .page(2))
        XCTAssertNil(EngageAction.parse(["type": "page", "page": 9]))
        XCTAssertNil(EngageAction.parse(["type": "teleport"]))
        XCTAssertNil(EngageAction.parse(["type": "openUrl", "url": "not a url"]))
        XCTAssertEqual(EngageAction.parse(["type": "copy", "value": "GOLD25"]), .copy("GOLD25"))
        XCTAssertFalse(EngageAction.safe(URL(string: "javascript:alert(1)")!))
        XCTAssertFalse(EngageAction.safe(URL(string: "data:text/html,hi")!))
        XCTAssertTrue(EngageAction.safe(URL(string: "myapp://topup")!))
        XCTAssertTrue(EngageAction.openUrl(URL(string: "https://a.test")!).navigates)
        XCTAssertFalse(EngageAction.copy("x").navigates)
    }

    private func message(_ id: String, event: String = "promo", priority: Int? = nil, holdout: Bool = false, updated: String = "2026-11-27T10:00:00.000Z") -> [String: Any] {
        var m: [String: Any] = ["id": id, "trigger": ["event": event], "layout": "modal", "title": id, "body": "b", "delaySeconds": 0, "maxShows": 3, "minHoursBetween": 0, "updatedAt": updated]
        if let priority { m["priority"] = priority }
        if holdout { m["holdout"] = true }
        return m
    }

    private func engine(_ messages: [[String: Any]], storage: EngageStorage = MemoryStorage()) async throws -> (InAppEngine, Reports) {
        let body = String(data: try JSONSerialization.data(withJSONObject: ["messages": messages]), encoding: .utf8)!
        let clock = Clock()
        let e = InAppEngine(storage: storage, now: { clock.date }, deliver: { $0() })
        let reports = Reports()
        e.bind(report: { reports.list.append(($0, $1)) }, fetch: { body })
        await e.refresh(force: true)
        return (e, reports)
    }

    final class Reports: @unchecked Sendable { var list: [(String, [String: String])] = [] }
    final class Seen: @unchecked Sendable { var ids: [String] = [] }

    func testPriorityBeatsRecencyAndHeldBackPeopleFallToTheNextMessage() async throws {
        let (e, reports) = try await engine([message("new", priority: 50, updated: "2026-11-28T10:00:00.000Z"), message("held", priority: 95, holdout: true), message("vip", priority: 80)])
        let seen = Seen()
        e.subscribe { seen.ids.append($0.id) }
        e.onEvent("promo", screen: nil)
        XCTAssertEqual(seen.ids, ["vip"], "the held-back message is skipped, the highest priority left wins")
        XCTAssertEqual(reports.list.filter { $0.0 == "inapp.held" }.map { $0.1["message"] }, ["held"])
        e.dismissed(e.messages.first { $0.id == "vip" }!)
        e.onEvent("promo", screen: nil)
        XCTAssertEqual(reports.list.filter { $0.0 == "inapp.held" }.count, 1, "reported once")
    }

    func testHeldBackIsRememberedAcrossLaunches() async throws {
        let storage = MemoryStorage()
        let (first, r1) = try await engine([message("held", holdout: true)], storage: storage)
        first.onEvent("promo", screen: nil)
        XCTAssertEqual(r1.list.count, 1)
        let (second, r2) = try await engine([message("held", holdout: true)], storage: storage)
        second.onEvent("promo", screen: nil)
        XCTAssertEqual(r2.list.count, 0, "this person was already reported as held for it")
        second.forget()
        XCTAssertNil(storage.get("inapp.held"))
    }

    func testAClickThatKeepsTheMessageOpenIsCountedOnceAndFreesTheSlotLater() async throws {
        let (e, reports) = try await engine([message("a")])
        let seen = Seen()
        e.subscribe { seen.ids.append($0.id) }
        e.onEvent("promo", screen: nil)
        let m = try XCTUnwrap(e.messages.first)
        e.shown(m)
        e.clicked(m, closing: false)
        e.clicked(m, closing: false)
        e.event("nps.rated", m, ["value": "4"])
        XCTAssertEqual(reports.list.filter { $0.0 == "inapp.clicked" }.count, 1)
        XCTAssertEqual(reports.list.last?.0, "nps.rated")
        XCTAssertEqual(reports.list.last?.1, ["message": "a", "value": "4"])
        e.onEvent("promo", screen: nil)
        XCTAssertEqual(seen.ids, ["a"], "still on screen, so nothing else is offered")
        e.released(m)
        e.onEvent("promo", screen: nil)
        XCTAssertEqual(seen.ids, ["a", "a"], "freed once it left the screen")
        e.clicked(m)
        XCTAssertEqual(reports.list.filter { $0.0 == "inapp.clicked" }.count, 2, "the second showing counts its own click")
    }

    private func make(_ t: FakeTransport, _ clock: Clock = Clock()) throws -> FtEngage {
        try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!, appVersion: "3.0.0"), storage: MemoryStorage(), transport: t, now: { clock.date })
    }

    func testOpeningTheAppIsReportedWhenASessionStartsAndTriggersMessages() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        let engine = try XCTUnwrap(engage.inApp)
        let body = String(data: try JSONSerialization.data(withJSONObject: ["messages": [message("welcome", event: "app.opened")]]), encoding: .utf8)!
        engine.bind(report: { _, _ in }, fetch: { body })
        await engine.refresh(force: true)
        let seen = Seen()
        engine.subscribe { seen.ids.append($0.id) }
        await engage.track("wallet.viewed")
        XCTAssertEqual(seen.ids, ["welcome"], "the first event of a session opens the app")
        await engage.flush(force: true)
        XCTAssertEqual(t.named("session.started").count, 1)
        XCTAssertEqual(t.named("app.opened").count, 1)
        await engage.track("wallet.viewed")
        await engage.flush(force: true)
        XCTAssertEqual(t.named("app.opened").count, 1, "once per session")
    }

    func testRegisterScreensSendsOnceAndStaysQuietOnFailure() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        let screens = [EngageScreen(route: "/transfer/:id", name: "Transfer"), EngageScreen(route: "/cards", name: " Cards "), EngageScreen(route: "cards", name: "Bad"), EngageScreen(route: "/x", name: "")]
        let ok = await engage.registerScreens(screens)
        XCTAssertTrue(ok)
        let call = try XCTUnwrap(t.sent.last { $0.path == "/v1/app/routes" })
        XCTAssertEqual(call.headers["authorization"], "Bearer pk_test_ios")
        let routes = try XCTUnwrap(call.body["routes"] as? [[String: String]])
        XCTAssertEqual(routes, [["route": "/cards", "name": "Cards"], ["route": "/transfer/:id", "name": "Transfer"]], "invalid ones left out, sorted, names trimmed")
        _ = await engage.registerScreens(screens.reversed())
        XCTAssertEqual(t.sent.filter { $0.path == "/v1/app/routes" }.count, 1, "the same list is not sent twice in a launch")
        _ = await engage.registerScreens([EngageScreen(route: "/new", name: "New")])
        XCTAssertEqual(t.sent.filter { $0.path == "/v1/app/routes" }.count, 2, "a changed list is")

        let offline = FakeTransport()
        offline.status = 500
        let other = try make(offline)
        let failed = await other.registerScreens(screens)
        XCTAssertFalse(failed)
        offline.status = 200
        let retried = await other.registerScreens(screens)
        XCTAssertTrue(retried)
        XCTAssertEqual(offline.sent.filter { $0.path == "/v1/app/routes" }.count, 2, "a failure is retried next time")
        let none = await other.registerScreens([EngageScreen(route: "nope", name: "x")])
        XCTAssertFalse(none)
    }
}
