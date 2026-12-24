import CryptoKit
import XCTest
@testable import FtEngage

private let served = try! P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 7, count: 32)).publicKey.x963Representation
private let other = try! P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 8, count: 32)).publicKey.x963Representation

/// Has a key (or not) and answers every other call with one unsealed reply.
private final class Unsealed: EngageTransport, EngageReader, EngageExchanger, @unchecked Sendable {
    var log: [String] = []
    let status: Int
    let body: String
    let keyStatus: Int

    init(_ status: Int, _ body: String, keyStatus: Int = 200) {
        self.status = status
        self.body = body
        self.keyStatus = keyStatus
    }

    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { try await exchange(url, headers: headers, body: body).0 }
    func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
        log.append("GET \(url.path)")
        return (keyStatus, Data("{\"kid\":\"k\",\"publicKey\":\"\(served.base64EncodedString())\"}".utf8))
    }
    func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
        log.append("POST \(url.path)")
        return (status, Data(self.body.utf8))
    }
}

private let api = URL(string: "https://api.example")!
private let events = URL(string: "https://api.example/v1/events")!

final class SealedRepliesTests: XCTestCase {
    private func send(_ server: Unsealed, _ policy: SealPolicy = SealPolicy()) async throws -> Int {
        try await SealedTransport(inner: server, endpoint: api, policy: policy).post(events, headers: [:], body: Data("{}".utf8))
    }

    private func refused(_ server: Unsealed, _ why: EnvelopeError, _ policy: SealPolicy = SealPolicy()) async {
        do {
            _ = try await send(server, policy)
            XCTFail("should be refused: \(why)")
        } catch {
            XCTAssertEqual(error as? EnvelopeError, why)
        }
    }

    func testASuccessThatIsNotSealedIsRefused() async {
        for (status, body) in [(200, "{\"ok\":true}"), (202, "{\"accepted\":1}"), (200, "<html>sign in</html>"), (200, "")] {
            await refused(Unsealed(status, body), .unsealedReply)
        }
    }

    func testAnUnsealedErrorStillArrivesWithItsStatus() async throws {
        for status in [404, 429, 502] {
            let got = try await send(Unsealed(status, "<html>no</html>"))
            XCTAssertEqual(got, status)
        }
    }

    func testWhenSealingIsRequiredAMissingKeySendsNothing() async {
        let s = Unsealed(200, "{}", keyStatus: 404)
        await refused(s, .required, SealPolicy(requireSealed: true))
        XCTAssertEqual(s.log, ["GET /v1/envelope/key"])
    }

    func testOnlyAPinnedKeyIsUsedAndAPinAloneForbidsPlain() async throws {
        let s = Unsealed(500, "{}")
        await refused(s, .keyNotPinned, SealPolicy(pinnedServerKeys: [other.base64EncodedString()]))
        XCTAssertEqual(s.log, ["GET /v1/envelope/key"])
        await refused(Unsealed(200, "{}", keyStatus: 404), .required, SealPolicy(pinnedServerKeys: [served.base64EncodedString()]))
        let got = try await send(Unsealed(500, "{}"), SealPolicy(pinnedServerKeys: [other.base64EncodedString(), served.base64EncodedString()]))
        XCTAssertEqual(got, 500)
    }

    func testTheSocketKeyObeysThePolicy() throws {
        XCTAssertNoThrow(try LiveKeys.accept(nil, policy: SealPolicy()))
        XCTAssertThrowsError(try LiveKeys.accept(nil, policy: SealPolicy(requireSealed: true)))
        let key = EnvelopeKey(kid: "k", publicKey: served)
        XCTAssertNoThrow(try LiveKeys.accept(key, policy: SealPolicy(pinnedServerKeys: [served.base64EncodedString()])))
        XCTAssertThrowsError(try LiveKeys.accept(key, policy: SealPolicy(pinnedServerKeys: [other.base64EncodedString()])))
    }

    func testAnSdkToldToRequireSealingWrapsItsTransportOrRefusesToStart() {
        var config = EngageConfig(publicKey: "pk_test_abcdefghijklmnopqrstuvwx", endpoint: api)
        config.requireSealed = true
        config.encrypt = false
        struct SendOnly: EngageTransport {
            func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
        }
        XCTAssertThrowsError(try FtEngage(config: config, transport: SendOnly()))
        XCTAssertNoThrow(try FtEngage(config: config, transport: Unsealed(200, "{}")))
    }
}
