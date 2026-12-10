import XCTest
@testable import FtEngage

final class LinkServer: EngageTransport, EngageExchanger, @unchecked Sendable {
    var up = true
    var opens: [[String: Any]] = []
    var installs: [[String: Any]] = []
    var openReply: [String: Any] = ["ok": true, "reengagement": false, "attributed": true, "deepLinkValue": ["route": "/cards/:id", "params": ["id": "gold"], "source": "ig", "campaign": "spring", "link": "l1", "deferred": false, "method": "click_id"]]
    var installReply: [String: Any] = ["confidence": "probable", "deepLinkValue": ["route": "/cards/gold", "params": [String: String](), "source": "ig", "campaign": "spring", "link": "l1", "deferred": true, "method": "probable"]]
    var status = 200

    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }

    func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
        if url.path == "/v1/graphql" { return (404, Data()) }
        guard up else { throw URLError(.notConnectedToInternet) }
        let sent = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        switch url.path {
        case "/v1/attribution/open":
            opens.append(sent)
            return (status, try JSONSerialization.data(withJSONObject: openReply))
        case "/v1/attribution/install":
            installs.append(sent)
            return (status, try JSONSerialization.data(withJSONObject: installReply))
        default:
            return (200, Data("{}".utf8))
        }
    }
}

@MainActor
final class Got { var links: [EngageDeepLink] = [] }

final class DeepLinkTests: XCTestCase {
    private func make(_ t: LinkServer, _ s: MemoryStorage = MemoryStorage(), _ c: Clock = Clock(), probable: Bool = true) throws -> FtEngage {
        var config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!, appId: "wallet-ios")
        config.probableMatching = probable
        return try FtEngage(config: config, storage: s, transport: t, now: { c.date })
    }

    private func registered(_ engage: FtEngage) async {
        await engage.flush(force: true)
    }

    func testALinkIsReportedOnceAndDeliveredToTheHandler() async throws {
        let t = LinkServer()
        let engage = try make(t)
        await registered(engage)
        let got = await Got()
        engage.onDeepLink { link in got.links.append(link) }
        await engage.handleLink(URL(string: "https://go.acme.test/spring")!)
        await engage.handleLink(URL(string: "https://go.acme.test/spring")!)
        XCTAssertEqual(t.opens.count, 1, "the same link opened again at once is reported once")
        XCTAssertEqual(t.opens[0]["url"] as? String, "https://go.acme.test/spring")
        let links = await got.links
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(links[0].route, "/cards/:id")
        XCTAssertEqual(links[0].params, ["id": "gold"])
        XCTAssertEqual(links[0].source, "ig")
        XCTAssertFalse(links[0].deferred)
        XCTAssertEqual(links[0].confidence, "exact")
    }

    func testOnlyHttpsLinksAreHandled() async throws {
        let t = LinkServer()
        let engage = try make(t)
        await registered(engage)
        for bad in ["myapp://cards/gold", "http://go.acme.test/x", "javascript:alert(1)", "file:///etc/passwd"] {
            await engage.handleLink(URL(string: bad)!)
        }
        XCTAssertTrue(t.opens.isEmpty)
    }

    func testALinkThatArrivesBeforeTheHandlerWaitsForIt() async throws {
        let t = LinkServer()
        let engage = try make(t)
        await registered(engage)
        await engage.handleLink(URL(string: "https://go.acme.test/early")!)
        let got = await Got()
        engage.onDeepLink { link in got.links.append(link) }
        try await Task.sleep(nanoseconds: 200_000_000)
        let links = await got.links
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(links[0].link, "l1")
    }

    func testAnOfflineLinkIsKeptAndSentWithTheNextFlush() async throws {
        let t = LinkServer()
        let s = MemoryStorage()
        let c = Clock()
        let engage = try make(t, s, c)
        await registered(engage)
        t.up = false
        await engage.handleLink(URL(string: "https://go.acme.test/offline")!)
        XCTAssertTrue(t.opens.isEmpty)
        XCTAssertNotNil(s.get("pending_link"))
        t.up = true
        let got = await Got()
        engage.onDeepLink { link in got.links.append(link) }
        await engage.flush(force: true)
        XCTAssertEqual(t.opens.count, 1)
        XCTAssertNil(s.get("pending_link"))
        let links = await got.links
        XCTAssertEqual(links.count, 1)
    }

    func testAPendingLinkSurvivesARestartAndIsDroppedAfterADay() async throws {
        let t = LinkServer()
        let s = MemoryStorage()
        let c = Clock()
        var engage = try make(t, s, c)
        await registered(engage)
        t.up = false
        await engage.handleLink(URL(string: "https://go.acme.test/restart")!)
        t.up = true
        engage = try make(t, s, c)
        await engage.flush(force: true)
        XCTAssertEqual(t.opens.count, 1, "a new run sends what the last one could not")

        t.up = false
        await engage.handleLink(URL(string: "https://go.acme.test/stale")!)
        c.date = c.date.addingTimeInterval(25 * 3600)
        t.up = true
        await engage.flush(force: true)
        XCTAssertEqual(t.opens.count, 1, "a link older than a day is dropped")
        XCTAssertNil(s.get("pending_link"))
    }

    func testADeliveredLinkIsNotRepeatedAfterARestart() async throws {
        let t = LinkServer()
        let s = MemoryStorage()
        let c = Clock()
        var engage = try make(t, s, c)
        await registered(engage)
        await engage.handleLink(URL(string: "https://go.acme.test/once")!)
        engage = try make(t, s, c)
        await engage.handleLink(URL(string: "https://go.acme.test/once")!)
        XCTAssertEqual(t.opens.count, 1)
        c.date = c.date.addingTimeInterval(20 * 60)
        await engage.handleLink(URL(string: "https://go.acme.test/once")!)
        XCTAssertEqual(t.opens.count, 2, "opening the same link later is a new open")
    }

    func testTheFirstOpenAsksForAProbableMatchAndDeliversTheDeferredLinkOnce() async throws {
        let t = LinkServer()
        let s = MemoryStorage()
        let engage = try make(t, s)
        let got = await Got()
        engage.onDeepLink { link in got.links.append(link) }
        await engage.reportAppleSearchAds()
        await engage.flush(force: true)
        XCTAssertEqual(t.installs.count, 1)
        XCTAssertEqual(t.installs[0]["probable"] as? Bool, true)
        let os = t.installs[0]["osVersion"] as? String ?? ""
        XCTAssertNotNil(os.range(of: #"^\d+\.\d+$"#, options: .regularExpression), "major.minor, got \(os)")
        let links = await got.links
        XCTAssertEqual(links.count, 1)
        XCTAssertTrue(links[0].deferred)
        XCTAssertEqual(links[0].confidence, "probable")
        XCTAssertEqual(links[0].route, "/cards/gold")

        let again = try make(t, s)
        await again.reportAppleSearchAds()
        await again.flush(force: true)
        XCTAssertEqual(t.installs.count, 1, "only the first open asks")
        let after = await got.links
        XCTAssertEqual(after.count, 1)
    }

    func testProbableMatchingCanBeTurnedOffAndSkipsExistingInstalls() async throws {
        let off = LinkServer()
        let engage = try make(off, MemoryStorage(), Clock(), probable: false)
        await engage.reportAppleSearchAds()
        await engage.flush(force: true)
        XCTAssertTrue(off.installs.isEmpty)

        let t = LinkServer()
        let s = MemoryStorage()
        let first = try make(t, s)
        await first.flush(force: true)
        let upgraded = try make(t, s)
        await upgraded.reportAppleSearchAds()
        await upgraded.flush(force: true)
        XCTAssertTrue(t.installs.isEmpty, "an app that was already registered is not a first open")
    }

    func testAUserActivityForAWebLinkIsHandled() async throws {
        let t = LinkServer()
        let engage = try make(t)
        await registered(engage)
        let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
        activity.webpageURL = URL(string: "https://go.acme.test/activity")
        XCTAssertTrue(engage.handleUserActivity(activity))
        XCTAssertFalse(engage.handleUserActivity(NSUserActivity(activityType: "other")))
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(t.opens.count, 1)
    }
}
