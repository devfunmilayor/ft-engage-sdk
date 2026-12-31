import XCTest
@testable import FtEngage

final class MemoryStorage: EngageStorage, @unchecked Sendable {
    var values: [String: String] = [:]
    func get(_ key: String) -> String? { values[key] }
    func set(_ key: String, _ value: String?) { values[key] = value }
}

final class FakeTransport: EngageTransport, @unchecked Sendable {
    var status = 200
    var sent: [(path: String, headers: [String: String], body: [String: Any])] = []
    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        sent.append((url.path, headers, (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]))
        return status
    }
    var events: [[String: Any]] { sent.filter { $0.path == "/v1/events" }.flatMap { ($0.body["events"] as? [[String: Any]]) ?? [] } }
    func named(_ n: String) -> [[String: Any]] { events.filter { $0["name"] as? String == n } }
}

final class Clock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_796_000_000)
}

final class FtEngageTests: XCTestCase {
    private func make(_ t: FakeTransport, _ s: MemoryStorage = MemoryStorage(), _ c: Clock = Clock()) throws -> FtEngage {
        s.set("screen.strict", "off")
        return try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!, appVersion: "3.0.0", appId: "examplewallet-ios"), storage: s, transport: t, now: { c.date })
    }

    func testMaskingMatchesTheOtherPlatforms() {
        XCTAssertEqual(redactText("Send ₦5,000 to ada@example.com, account 0123456789, step 2"), "Send ₦••• to •••@•••, account ••••••••••, step 2")
        XCTAssertNil(redactText("   "))
    }

    func testRefusesASecretKey() {
        XCTAssertThrowsError(try FtEngage(config: EngageConfig(publicKey: "sk_live_x", endpoint: URL(string: "https://x")!)))
    }

    func testADeclaredTaskIsSentAsItsOwnEventAndAnEmptyNameAsNothing() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        await engage.taskStarted(" renew_licence ")
        await engage.taskFinished("  ")
        await engage.flush()
        XCTAssertEqual(t.named("ft.task").count, 1)
        XCTAssertEqual(t.named("ft.task").first?["props"] as? [String: String], ["task": "renew_licence", "state": "started"])
    }

    func testRegistersIdentifiesThenSendsEvents() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        await engage.identify("ada", email: "ada@example.com")
        await engage.track("transfer.sent", ["method": "bank"])
        await engage.track("Bad Name")
        await engage.flush()
        XCTAssertEqual(t.sent.map(\.path), ["/v1/register", "/v1/identify", "/v1/events"])
        XCTAssertEqual(t.sent[0].headers["authorization"], "Bearer pk_test_ios")
        XCTAssertEqual(t.sent[0].headers["x-engage-app"], "examplewallet-ios")
        XCTAssertEqual(t.sent[0].body["platform"] as? String, "ios")
        XCTAssertEqual(t.sent[0].body["appId"] as? String, "examplewallet-ios")
        let sent = t.named("transfer.sent").first
        XCTAssertEqual(sent?["userId"] as? String, "ada")
        XCTAssertNotNil((sent?["eventId"] as? String)?.range(of: "^evt_[a-z0-9]{24}$", options: .regularExpression))
        XCTAssertTrue(t.named("Bad Name").isEmpty)
    }

    func testRevenueIsSentBesideThePropsInTheSmallestUnit() async throws {
        let t = FakeTransport()
        let s = MemoryStorage()
        t.status = 503
        let first = try make(t, s)
        await first.track("purchase.completed", ["sku": "data-5gb"], revenue: try Revenue(250_000, "NGN"))
        await first.track("purchase.viewed", ["sku": "data-5gb"])
        await first.flush()
        t.status = 200
        t.sent.removeAll()
        let engage = try make(t, s)
        await engage.flush()
        let sent = try XCTUnwrap(t.named("purchase.completed").first)
        let revenue = try XCTUnwrap(sent["revenue"] as? [String: Any])
        XCTAssertEqual(revenue["amount"] as? Int, 250_000)
        XCTAssertEqual(revenue["currency"] as? String, "NGN")
        XCTAssertEqual(sent["props"] as? [String: String], ["sku": "data-5gb"])
        XCTAssertNil(try XCTUnwrap(t.named("purchase.viewed").first)["revenue"])
    }

    func testRefusesMoneyThatIsNotWholeOrACurrencyThatIsNotACode() throws {
        XCTAssertNoThrow(try Revenue(0, "NGN"))
        XCTAssertNoThrow(try Revenue(1_000_000_000_000, "USD"))
        XCTAssertThrowsError(try Revenue(-1, "NGN"))
        XCTAssertThrowsError(try Revenue(1_000_000_000_001, "NGN"))
        for bad in ["ngn", "NG", "NGNN", "NGN\n", "naira", "ÄGN"] { XCTAssertThrowsError(try Revenue(1, bad), bad) }
    }

    func testRegistersTheBundleIdWhenNoAppIdIsSet() async throws {
        let t = FakeTransport()
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!), storage: MemoryStorage(), transport: t, now: { Date(timeIntervalSince1970: 1_796_000_000) })
        await engage.flush()
        let sent = t.sent.first { $0.path == "/v1/register" }?.body["appId"] as? String
        XCTAssertEqual(sent, Bundle.main.bundleIdentifier)
    }

    func testKeepsEventsOnFailureAndSurvivesRestart() async throws {
        let t = FakeTransport()
        let s = MemoryStorage()
        let engage = try make(t, s)
        await engage.flush()
        await engage.track("a.one")
        t.status = 503
        await engage.flush()
        let waiting = await engage.pending
        XCTAssertEqual(waiting, 3, "session.started, app.opened and the event")
        let restarted = try make(FakeTransport(), s)
        let pendingAfter = await restarted.pending
        let sameId = await restarted.installId == engage.installId
        XCTAssertEqual(pendingAfter, 3)
        XCTAssertTrue(sameId)
    }

    func testScreensContentErrorsAndRageTaps() async throws {
        let t = FakeTransport()
        let engage = try make(t)
        await engage.screen("TopUpViewController")
        let page = ScreenContent(title: "Top up", texts: ["Wallet balance ₦12,500.00"], buttons: ["Continue"], fields: [ScreenField(label: "Amount", filled: false, error: "Enter at least ₦100")], errors: [ScreenError(placement: "field", message: "Enter at least ₦100", field: "Amount")])
        await engage.content(page)
        await engage.content(page)
        for _ in 0..<3 { await engage.tap(x: 0.5, y: 0.9, label: "Continue") }
        await engage.flush()
        XCTAssertEqual(t.named("screen.changed").count, 1)
        let props = t.named("screen.changed")[0]["props"] as? [String: Any]
        XCTAssertEqual(props?["texts"] as? String, "Wallet balance ₦•••")
        XCTAssertEqual(props?["fields"] as? String, "Amount (empty, error)")
        XCTAssertEqual((t.named("ui.error_shown").first?["props"] as? [String: Any])?["message"] as? String, "Enter at least ₦•••")
        XCTAssertEqual(t.named("ui.rage_tap").count, 1)
        XCTAssertEqual(t.named("screen.viewed").first?["screen"] as? String, "TopUpViewController")
    }

    func testErrorsCarryTheTrailOnceAMinute() async throws {
        let t = FakeTransport()
        let c = Clock()
        let engage = try make(t, MemoryStorage(), c)
        await engage.screen("Send")
        await engage.tap(x: 0.1, y: 0.1, label: "Send")
        let stack = ["0   ExampleWallet   0x0001 SendViewModel.submit() + 120", "1   UIKitCore   0x0002 -[UIApplication sendAction:] + 96"]
        await engage.error(type: "TransferError", message: "Card 4111111111111111 declined", stack: stack)
        await engage.error(type: "TransferError", message: "Card 4111111111111111 declined", stack: stack)
        c.date = c.date.addingTimeInterval(61)
        await engage.error(type: "TransferError", message: "again", stack: stack, fatal: true)
        await engage.flush()
        let errors = t.named("app.error").map { $0["props"] as! [String: Any] }
        XCTAssertEqual(errors.count, 2)
        XCTAssertEqual(errors[0]["message"] as? String, "Card •••••••••••••••• declined")
        XCTAssertEqual(errors[0]["frames"] as? String, "SendViewModel.submit() + 120")
        XCTAssertEqual(errors[0]["trail"] as? String, "Send > tap Send")
        XCTAssertEqual(errors[1]["fatal"] as? Bool, true)
    }

    func testLinksReportWhereTheyCameFromOnce() async throws {
        XCTAssertEqual(readLink(URL(string: "examplewallet://open?utm_source=meta&fbclid=Ab1")!)?.clickIdType, "meta")
        XCTAssertNil(readLink(URL(string: "examplewallet://plain")!))
        let t = FakeTransport()
        let engage = try make(t)
        await engage.opened(from: URL(string: "examplewallet://open?utm_source=tiktok&ttclid=T9")!)
        await engage.opened(from: URL(string: "examplewallet://open?utm_source=tiktok&ttclid=T10")!)
        await engage.flush()
        XCTAssertEqual(t.sent.filter { $0.path == "/v1/attribution/install" }.count, 1)
        let props = t.named("link.opened").first?["props"] as? [String: Any]
        XCTAssertEqual(props?["source"] as? String, "tiktok")
        XCTAssertEqual(props?["medium"] as? String, "paid")
    }

    func testInstallSourceIsReportedOnceAfterRegisteringAndAppleTokensAreTriedThreeTimes() async throws {
        let t = FakeTransport()
        let s = MemoryStorage()
        let c = Clock()
        let engage = try make(t, s, c)
        let fresh = await engage.needsInstallSource
        XCTAssertTrue(fresh)
        await engage.reportInstallSource(referrer: "utm_source=apple")
        let paths = t.sent.map(\.path)
        XCTAssertLessThan(paths.firstIndex(of: "/v1/register")!, paths.firstIndex(of: "/v1/attribution/install")!)
        XCTAssertEqual(t.sent.first { $0.path == "/v1/attribution/install" }?.body["referrer"] as? String, "utm_source=apple")
        await engage.reportInstallSource(referrer: "again")
        await engage.flush(force: true)
        XCTAssertEqual(t.sent.filter { $0.path == "/v1/attribution/install" }.count, 1)

        let offline = FakeTransport()
        offline.status = 503
        let kept = MemoryStorage()
        let first = try make(offline, kept, c)
        await first.reportInstallSource(appleToken: "apple-token-1")
        let online = FakeTransport()
        let second = try make(online, kept, c)
        await second.flush(force: true)
        await second.flush(force: true)
        XCTAssertEqual(online.sent.filter { $0.path == "/v1/attribution/install" }.count, 1, "waits 30 seconds before asking again")
        for _ in 0..<3 {
            c.date = c.date.addingTimeInterval(31)
            await second.flush(force: true)
        }
        let sent = online.sent.filter { $0.path == "/v1/attribution/install" }
        XCTAssertEqual(sent.count, 3)
        XCTAssertEqual(sent.last?.body["appleToken"] as? String, "apple-token-1")
        XCTAssertNil(sent.last?.body["tries"])
        let done = await second.needsInstallSource
        XCTAssertFalse(done)
    }
}
