import XCTest
@testable import FtEngage

/// Answers Sync like the server: every step sent succeeds, unless told to stop at events.
final class SyncServer: EngageTransport, EngageExchanger, @unchecked Sendable {
    var inputs: [[String: Any]] = []
    var paths: [String] = []
    var stopEvents: Int?
    var hasSync = true

    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        paths.append(url.path)
        return 200
    }

    func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
        guard url.path == "/v1/graphql" else { return (try await post(url, headers: headers, body: body), Data()) }
        paths.append(url.path)
        guard hasSync else { return (404, Data()) }
        let request = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        XCTAssertEqual(request["id"] as? String, "Sync.v1")
        XCTAssertNil(request["query"])
        let input = (request["variables"] as! [String: Any])["input"] as! [String: Any]
        inputs.append(input)
        let stop = input["events"] != nil ? stopEvents : nil
        let done: [String: Any] = [
            "register": input["register"] != nil,
            "logout": input["logout"] as? Bool ?? false,
            "identify": input["identify"] != nil,
            "consents": (input["consents"] as? [Any])?.count ?? 0,
            "issues": (input["issues"] as? [Any])?.count ?? 0,
            "events": input["events"] != nil && stop == nil,
            "eventsStatus": input["events"] == nil ? 0 : (stop ?? 200),
        ]
        let sync: [String: Any] = ["done": done, "stopped": stop.map { ["step": "events", "status": $0] as [String: Any] } ?? NSNull()]
        return (200, try JSONSerialization.data(withJSONObject: ["data": ["sync": sync]]))
    }
}

final class RefusingServer: EngageTransport, EngageExchanger, @unchecked Sendable {
    var paths: [String] = []

    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        paths.append(url.path)
        return 200
    }

    func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
        if url.path == "/v1/graphql" { return (404, Data()) }
        if url.path == "/v1/identify" { return (401, Data("{\"error\":\"identity_expired\"}".utf8)) }
        return (try await post(url, headers: headers, body: body), Data())
    }
}

final class Reasons: @unchecked Sendable {
    var all: [String] = []
}

final class SyncTests: XCTestCase {
    func testARefusedIdentityProofDoesNotHoldBackEvents() async throws {
        let server = RefusingServer()
        let e = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!), storage: MemoryStorage(), transport: server)
        let reasons = Reasons()
        await e.onIdentityRefused { reasons.all.append($0) }
        await e.identify("ada")
        await e.track("transfer.sent")
        await e.flush(force: true)
        XCTAssertEqual(reasons.all, ["identity_expired"])
        XCTAssertTrue(server.paths.contains("/v1/events"))
    }

    private func make(_ t: SyncServer, _ c: Clock = Clock()) throws -> FtEngage {
        try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com/")!, appVersion: "3.0.0"), storage: MemoryStorage(), transport: t, now: { c.date })
    }

    func testAFlushIsOneSyncRequestWithRegistrationIdentityAndEvents() async throws {
        let server = SyncServer()
        let e = try make(server)
        await e.identify("ada")
        await e.track("transfer.sent")
        await e.flush(force: true)
        XCTAssertEqual(Set(server.paths), ["/v1/graphql"])
        XCTAssertTrue(server.inputs.contains { $0["register"] != nil })
        XCTAssertTrue(server.inputs.contains { $0["identify"] != nil })
        XCTAssertTrue(server.inputs.contains { $0["events"] != nil })
        let count = server.inputs.count
        await e.flush(force: true)
        XCTAssertEqual(server.inputs.count, count, "nothing left to send")
    }

    func testWhenSyncStopsAtEventsTheyAreKeptAndEarlierStepsAreNotResent() async throws {
        let server = SyncServer()
        server.stopEvents = 429
        let e = try make(server)
        await e.track("cart.viewed")
        await e.flush(force: true)
        server.stopEvents = nil
        await e.flush(force: true)
        let last = try XCTUnwrap(server.inputs.last)
        XCTAssertNil(last["register"])
        let events = ((last["events"] as? [String: Any])?["events"] as? [[String: Any]]) ?? []
        XCTAssertTrue(events.contains { $0["name"] as? String == "cart.viewed" })
    }

    func testAServerWithoutSyncGetsTheRestCallsAndTheSdkStopsTrying() async throws {
        let server = SyncServer()
        server.hasSync = false
        let e = try make(server)
        await e.track("app.opened")
        await e.flush(force: true)
        await e.track("cart.viewed")
        await e.flush(force: true)
        XCTAssertEqual(server.paths.filter { $0 == "/v1/graphql" }.count, 1)
        XCTAssertTrue(server.paths.contains("/v1/register"))
        XCTAssertEqual(server.paths.filter { $0 == "/v1/events" }.count, 2)
    }
}
