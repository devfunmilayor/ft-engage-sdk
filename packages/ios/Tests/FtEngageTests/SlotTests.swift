import XCTest
@testable import FtEngage

final class SlotTests: XCTestCase {
    private final class Log: @unchecked Sendable {
        var events: [(String, [String: String])] = []
        var offered: [String] = []
        var names: [String] { events.map(\.0) }
    }

    /// A server that keeps every request, for the reports.
    private final class Server: EngageTransport, EngageExchanger, EngageReader, @unchecked Sendable {
        private let lock = NSLock()
        private var posts: [(String, [String: Any])] = []
        private var reads: [String] = []
        var status = 200
        var reply = "{}"

        func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { try await exchange(url, headers: headers, body: body).0 }
        func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
            let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            lock.withLock { posts.append((url.path, json)) }
            if url.path == "/v1/app-look" || url.path == "/v1/slots" { return (status, Data(reply.utf8)) }
            return url.path == "/v1/graphql" ? (404, Data()) : (200, Data("{}".utf8))
        }
        func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
            lock.withLock { reads.append(url.absoluteString) }
            return (200, Data(#"{"messages":[]}"#.utf8))
        }
        func bodies(_ path: String) -> [[String: Any]] { lock.withLock { posts.filter { $0.0 == path }.map(\.1) } }
        var feeds: [String] { lock.withLock { reads.filter { $0.contains("/v1/in-app") } } }
    }

    private func slotMessage(_ id: String, slot: String = "home_top", priority: Int = 50, layout: String = "banner", more: [String: Any] = [:]) -> [String: Any] {
        ["id": id, "trigger": ["event": "app.opened"], "layout": "modal", "title": "t", "body": "b", "slot": slot, "priority": priority, "direct": true,
         "design": ["layout": layout, "adapt": 1, "pages": [["blocks": [["type": "heading", "text": "Hi"]]]]]].merging(more) { $1 }
    }

    private func engine(_ messages: [[String: Any]], _ log: Log, _ storage: MemoryStorage = MemoryStorage()) async throws -> InAppEngine {
        let e = InAppEngine(storage: storage, now: { Date() }, deliver: { $0() })
        let body = String(data: try JSONSerialization.data(withJSONObject: ["messages": messages]), encoding: .utf8)!
        e.bind(report: { log.events.append(($0, $1)) }, fetch: { body })
        e.subscribe { log.offered.append($0.id) }
        await e.refresh(force: true)
        return e
    }

    func testSlotMessagesNeverShowOverTheApp() async throws {
        let log = Log()
        let e = try await engine([slotMessage("a")], log)
        e.onEvent("app.opened", screen: nil)
        XCTAssertEqual(log.offered, [])
        XCTAssertEqual(e.slotMessage("home_top")?.id, "a")
        XCTAssertNil(e.slotMessage("other"))
    }

    func testTheHighestPriorityFillsTheSlotAndClosingPassesItOn() async throws {
        let log = Log()
        let storage = MemoryStorage()
        let messages = [slotMessage("low", priority: 10), slotMessage("held", priority: 90, more: ["holdout": true]), slotMessage("top", priority: 80), slotMessage("modal", priority: 99, layout: "modal")]
        let e = try await engine(messages, log, storage)
        XCTAssertEqual(e.slotMessage("home_top")?.id, "top")
        XCTAssertEqual(e.slotMessage("home_top")?.id, "top")
        XCTAssertEqual(log.events.map(\.0), ["inapp.held"], "held back once, and a modal never fills a slot")
        let top = e.slotMessage("home_top")!
        e.setSession("s1")
        e.slotShown(top)
        e.slotShown(top)
        e.setSession("s2")
        e.slotShown(top)
        XCTAssertEqual(log.events.filter { $0.0 == "inapp.shown" }.map(\.1), [["message": "top"], ["message": "top"]], "once per session")
        e.slotClosed(top)
        XCTAssertEqual(log.names.last, "inapp.dismissed")
        XCTAssertEqual(e.slotMessage("home_top")?.id, "low")
        let again = InAppEngine(storage: storage, now: { Date() })
        XCTAssertEqual(again.slotMessage("home_top")?.id, "low", "cached first, and a closed one stays closed")
        again.setConsented(false)
        XCTAssertNil(again.slotMessage("home_top"))
    }

    private func make(_ server: Server, _ clock: Clock, _ storage: MemoryStorage = MemoryStorage(), share: Bool = true, consent: Bool = false) throws -> FtEngage {
        var config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!, appVersion: "3.0.0", requireConsent: consent)
        config.shareDesign = share
        return try FtEngage(config: config, storage: storage, transport: server, now: { clock.date })
    }

    func testTheFeedSaysWhatIsDrawnOnlyOnceSomethingDrawsIt() async throws {
        let server = Server(), storage = MemoryStorage()
        let engage = try make(server, Clock(), storage)
        _ = await engage.fetchInApp()
        XCTAssertFalse(server.feeds.last!.contains("renderer"))
        await engage.drawsInApp()
        XCTAssertTrue(server.feeds.last!.hasSuffix("&renderer=2"), server.feeds.last!)
        let next = try make(server, Clock(), storage)
        _ = await next.fetchInApp()
        XCTAssertTrue(server.feeds.last!.hasSuffix("&renderer=2"), "kept")
    }

    func testTheAppLookIsSentWhenItChangesAtMostOnceADay() async throws {
        let server = Server(), clock = Clock()
        let engage = try make(server, clock)
        let look = EngageAppLook(light: ["primary": "#0B7A5A"], baseSize: 17, buttonHeight: 48, sources: ["primary": "auto"])
        let first = await engage.reportAppLook(look)
        XCTAssertTrue(first)
        let sent = server.bodies("/v1/app-look")[0]
        XCTAssertEqual(Set(sent.keys), ["v", "installId", "platform", "sdk", "sdkVersion", "appVersion", "build", "schemes", "type", "button", "sources"])
        XCTAssertEqual(sent["sdk"] as? String, "ios")
        let same = await engage.reportAppLook(look)
        XCTAssertFalse(same)
        let dark = await engage.reportAppLook(EngageAppLook(dark: ["primary": "#7BD8C0"]))
        XCTAssertFalse(dark, "within the day")
        clock.date = clock.date.addingTimeInterval(90_000)
        let later = await engage.reportAppLook(EngageAppLook(dark: ["primary": "#7BD8C0"]))
        XCTAssertTrue(later)
        let schemes = server.bodies("/v1/app-look")[1]["schemes"] as! [String: Any]
        XCTAssertNotNil(schemes["light"] as? [String: String], "the last light scheme goes along")
        XCTAssertNotNil(schemes["dark"] as? [String: String])
    }

    func testNothingIsReportedWhenTurnedOffOrWithoutConsentAndAnOldServerIsLeftAlone() async throws {
        let server = Server()
        let off = try make(server, Clock(), share: false)
        let a = await off.reportAppLook(EngageAppLook(light: ["primary": "#000000"]))
        let waiting = try make(server, Clock(), consent: true)
        let b = await waiting.reportAppLook(EngageAppLook(light: ["primary": "#000000"]))
        let c = await waiting.slotSeen("home_top")
        XCTAssertFalse(a || b || c)
        XCTAssertEqual(server.bodies("/v1/app-look").count + server.bodies("/v1/slots").count, 0)
        server.status = 404
        let clock = Clock()
        let old = try make(server, clock)
        _ = await old.reportAppLook(EngageAppLook(light: ["primary": "#000000"]))
        clock.date = clock.date.addingTimeInterval(90_000)
        _ = await old.reportAppLook(EngageAppLook(light: ["primary": "#111111"]))
        XCTAssertEqual(server.bodies("/v1/app-look").count, 1, "stopped until the next version")
    }

    func testSlotsThatAppearTogetherAreReportedOnce() async throws {
        let server = Server()
        let engage = try make(server, Clock())
        async let a = engage.slotSeen("home_top", screen: "home", width: 361.4, height: 90)
        async let b = engage.slotSeen("offers")
        async let bad = engage.slotSeen("Not An Id")
        let results = await [a, b, bad]
        XCTAssertEqual(results, [true, true, false])
        let bodies = server.bodies("/v1/slots")
        XCTAssertEqual(bodies.count, 1)
        let slots = bodies[0]["slots"] as! [[String: Any]]
        XCTAssertEqual(slots.map { $0["id"] as! String }, ["home_top", "offers"])
        XCTAssertEqual(slots[0]["width"] as? Int, 361)
        XCTAssertEqual(slots[0]["screen"] as? String, "home")
        XCTAssertEqual(Set(bodies[0].keys), ["v", "installId", "platform", "sdk", "sdkVersion", "appVersion", "build", "slots"])
        let again = await engage.slotSeen("offers")
        XCTAssertFalse(again)
    }
}
