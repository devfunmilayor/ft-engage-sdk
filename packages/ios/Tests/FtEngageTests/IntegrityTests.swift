import XCTest
@testable import FtEngage

final class IntegrityServer: EngageTransport, EngageReader, EngageExchanger, @unchecked Sendable {
    let risk: Int
    var reports: [[String: Any]] = []
    var sent: [(path: String, body: [String: Any])] = []
    init(risk: Int) { self.risk = risk }
    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        sent.append((url.path, (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]))
        return 200
    }
    func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
        (200, try JSONSerialization.data(withJSONObject: ["nonce": String(repeating: "N", count: 43)]))
    }
    func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
        reports.append(try JSONSerialization.jsonObject(with: body) as! [String: Any])
        return (200, try JSONSerialization.data(withJSONObject: ["risk": risk, "verified": true]))
    }
    var events: [[String: Any]] { sent.filter { $0.path == "/v1/events" }.flatMap { ($0.body["events"] as? [[String: Any]]) ?? [] } }
}

struct FixedToken: IntegrityTokenProvider {
    func token(nonce: String, storage: EngageStorage) async -> [String: Any]? { ["kind": "app_attest_assertion", "keyId": "a2V5LWlkLWZvci10ZXN0cy0xMjM=", "assertion": "token-for-\(nonce)"] }
}

final class IntegrityTests: XCTestCase {
    func testRiskAndBandsMatchTheSharedCases() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/conformance/integrity.json")
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for case let c as [String: Any] in fixture["cases"] as! [Any] {
            XCTAssertEqual(riskOf(c["checks"] as! [String]), c["risk"] as? Int)
            XCTAssertEqual(bandOf(c["risk"] as! Int), c["band"] as? String)
        }
    }

    func testReportsOnceADayAndAnEventWhenTheBandChanges() async throws {
        let t = IntegrityServer(risk: 60)
        let clock = Clock()
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: MemoryStorage(), transport: t, now: { clock.date })
        await engage.setIntegrity(checks: { ["jailbreak", "debugger"] }, token: FixedToken())
        let first = await engage.checkIntegrity()
        XCTAssertEqual(first, IntegrityResult(risk: 60, band: "high", checks: ["jailbreak", "debugger"], verified: true))
        XCTAssertEqual(t.reports.first?["nonce"] as? String, String(repeating: "N", count: 43))
        XCTAssertEqual((t.reports.first?["token"] as? [String: Any])?["assertion"] as? String, "token-for-\(String(repeating: "N", count: 43))")
        let again = await engage.checkIntegrity()
        XCTAssertNil(again, "once a day")
        clock.date = clock.date.addingTimeInterval(86_401)
        await engage.checkIntegrity()
        await engage.flush(force: true)
        let events = t.events.filter { $0["name"] as? String == "app.integrity" }
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual((events.first?["props"] as? [String: Any])?["checks"] as? String, "jailbreak,debugger")
    }

    func testThisMachineIsCleanApartFromWhatItIs() {
        let checks = IOSIntegrity.checks(bundleId: "io.example.wallet")
        XCTAssertFalse(checks.contains("hooked"))
        XCTAssertTrue(checks.contains("tampered"), "a test runner is not the wallet app")
    }
}
