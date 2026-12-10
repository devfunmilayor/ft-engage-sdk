import XCTest
@testable import FtEngage

final class InAppTests: XCTestCase {
    private var fixture: [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/in_app.json")
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }

    func testConformance() async throws {
        let f = fixture
        let messages = f["messages"] as! [String: Any]
        let start = ISO8601DateFormatter().date(from: f["start"] as! String)!
        for c in f["cases"] as! [[String: Any]] {
            let name = c["name"] as! String
            let clock = Clock()
            clock.date = start
            let feed = try JSONSerialization.data(withJSONObject: ["messages": (c["feed"] as! [String]).map { messages[$0]! }])
            let body = String(data: feed, encoding: .utf8)!
            let engine = InAppEngine(storage: MemoryStorage(), now: { clock.date }, deliver: { $0() })
            final class Seen: @unchecked Sendable { var ids: [String] = []; var reports: [(String, [String: String])] = [] }
            let seen = Seen()
            engine.bind(report: { seen.reports.append(($0, $1)) }, fetch: { body })
            engine.subscribe { seen.ids.append($0.id) }
            var byId: [String: InAppMessage] = [:]
            for step in c["steps"] as! [[String: Any]] {
                let before = seen.ids.count
                let reportsBefore = seen.reports.count
                defer {
                    let held = seen.reports[reportsBefore...].filter { $0.0 == "inapp.held" }.map { $0.1["message"] }
                    XCTAssertEqual(held, (step["reportedHeld"] as? String).map { [$0] } ?? [], "\(name): held reports")
                }
                if step["refresh"] != nil {
                    await engine.refresh(force: true)
                    engine.messages.forEach { byId[$0.id] = $0 }
                    XCTAssertEqual(seen.ids.count > before ? seen.ids.last : nil, step["expect"] as? String, "\(name): refresh")
                } else if let event = step["event"] as? String {
                    engine.onEvent(event, screen: step["screen"] as? String)
                    XCTAssertEqual(seen.ids.count > before ? seen.ids.last : nil, step["expect"] as? String, "\(name): \(event)")
                } else if let id = step["shown"] as? String {
                    engine.shown(byId[id]!)
                } else if let id = step["clicked"] as? String {
                    engine.clicked(byId[id]!)
                } else if let id = step["dismissed"] as? String {
                    engine.dismissed(byId[id]!)
                } else if let hours = step["advanceHours"] as? Int {
                    clock.date = clock.date.addingTimeInterval(Double(hours) * 3600)
                }
            }
        }
    }

    func testLayouts() {
        let f = fixture
        let messages = f["messages"] as! [String: Any]
        for (id, want) in f["layouts"] as! [String: [String: Any]] {
            let m = InAppMessage.parse(messages[id]!)!
            XCTAssertEqual(m.position.rawValue, want["position"] as? String, id)
            XCTAssertEqual(m.parts.map(\.rawValue), want["parts"] as? [String], id)
            XCTAssertEqual(m.design?.pages.count, want["designPages"] as? Int, id)
        }
        XCTAssertNil(InAppMessage.parse(messages["broken"]!))
    }

    func testTheClientFetchesTheFeedAndReportsReactions() async throws {
        final class Reading: EngageTransport, EngageReader, @unchecked Sendable {
            let inner = FakeTransport()
            var reads: [String] = []
            let feed: String
            init(feed: String) { self.feed = feed }
            func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { try await inner.post(url, headers: headers, body: body) }
            func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
                reads.append(url.absoluteString)
                return (200, Data(feed.utf8))
            }
        }
        let welcome = (fixture["messages"] as! [String: Any])["welcome"]!
        let feed = String(data: try JSONSerialization.data(withJSONObject: ["messages": [welcome]]), encoding: .utf8)!
        let t = Reading(feed: feed)
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: MemoryStorage(), transport: t)
        let engine = try XCTUnwrap(engage.inApp)
        await engine.refresh(force: true)
        let id = await engage.installId
        XCTAssertEqual(t.reads, ["https://api.example.com/v1/in-app?installId=\(id)"])
        let offered = expectation(description: "offered")
        final class Box: @unchecked Sendable { var m: InAppMessage? }
        let box = Box()
        engine.subscribe { box.m = $0; offered.fulfill() }
        await engage.track("app.opened")
        await fulfillment(of: [offered], timeout: 2)
        engine.shown(box.m!)
        engine.clicked(box.m!)
        try await Task.sleep(nanoseconds: 100_000_000)
        await engage.flush(force: true)
        XCTAssertEqual(t.inner.named("inapp.shown").count, 1)
        XCTAssertEqual(t.inner.named("inapp.clicked").count, 1)
    }
}
