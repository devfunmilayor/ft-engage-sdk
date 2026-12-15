import CryptoKit
import XCTest
@testable import FtEngage

private final class FakeServer: @unchecked Sendable {
    var log: [String] = []
    var inner: [[String: Any]] = []
    var keyStatus = 200
    var staleOnce = false
    let priv = try! P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 7, count: 32))
    let kid = "testkey000000001"

    func respond(method: String, url: URL, body: Data?) throws -> (Int, Data) {
        log.append("\(method) \(url.path)")
        if url.path == "/v1/envelope/key" {
            if keyStatus != 200 { return (keyStatus, Data("{}".utf8)) }
            let j: [String: Any] = ["kid": kid, "publicKey": priv.publicKey.x963Representation.base64EncodedString(), "now": Int64(Date().timeIntervalSince1970 * 1000) + 5000]
            return (200, try JSONSerialization.data(withJSONObject: j))
        }
        guard url.path == "/v1/x" else {
            inner.append(["plain": true, "path": url.path])
            return (202, Data("{\"ok\":true}".utf8))
        }
        if staleOnce {
            staleOnce = false
            return (400, Data("{\"error\":\"stale_request\"}".utf8))
        }
        let sealed = try JSONSerialization.jsonObject(with: body!) as! [String: Any]
        let epk = sealed["epk"] as! String
        let secret = try priv.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: Data(base64Encoded: epk)!))
        func derive(_ d: String) -> SymmetricKey { secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("ft-engage-envelope-v1".utf8), sharedInfo: Data("\(kid)|\(d)".utf8), outputByteCount: 32) }
        let raw = Data(base64Encoded: sealed["ct"] as! String)!
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: Data(base64Encoded: sealed["iv"] as! String)!), ciphertext: raw.dropLast(16), tag: raw.suffix(16))
        let clear = try AES.GCM.open(box, using: derive("req"), authenticating: Data("ft-engage-envelope-v1|req|\(kid)|\(epk)".utf8))
        let n = Int(clear[0]) << 24 | Int(clear[1]) << 16 | Int(clear[2]) << 8 | Int(clear[3])
        let call = try JSONSerialization.jsonObject(with: clear.subdata(in: 4..<(4 + n))) as! [String: Any]
        inner.append(call)
        var answer = Data("{\"s\":202,\"b\":{\"accepted\":1}}".utf8)
        let len = answer.count
        var padded = Data([UInt8(len >> 24), UInt8((len >> 16) & 255), UInt8((len >> 8) & 255), UInt8(len & 255)]) + answer
        padded.append(Data(count: 256 - padded.count))
        answer = padded
        let iv = Data(repeating: 1, count: 12)
        let out = try AES.GCM.seal(answer, using: derive("res"), nonce: AES.GCM.Nonce(data: iv), authenticating: Data("ft-engage-envelope-v1|res|\(kid)|\(epk)|\(call["n"] as! String)".utf8))
        let reply: [String: Any] = ["v": 1, "iv": iv.base64EncodedString(), "ct": (out.ciphertext + out.tag).base64EncodedString()]
        return (200, try JSONSerialization.data(withJSONObject: reply))
    }
}

private struct FakeInner: EngageTransport, EngageReader, EngageExchanger {
    let server: FakeServer
    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { try server.respond(method: "POST", url: url, body: body).0 }
    func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) { try server.respond(method: "POST", url: url, body: body) }
    func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) { try server.respond(method: "GET", url: url, body: nil) }
}

final class SealedTransportTests: XCTestCase {
    private func transport(_ s: FakeServer) -> SealedTransport { SealedTransport(inner: FakeInner(server: s), endpoint: URL(string: "https://api.example")!) }

    func testCallsGoSealedThroughOneEndpointAndTheRealAnswerComesBack() async throws {
        let s = FakeServer()
        let t = transport(s)
        let status = try await t.post(URL(string: "https://api.example/v1/events?x=1")!, headers: ["authorization": "Bearer pk_test_abc", "content-type": "application/json"], body: Data("{\"events\":[]}".utf8))
        XCTAssertEqual(status, 202)
        XCTAssertEqual(s.log, ["GET /v1/envelope/key", "POST /v1/x"])
        let call = s.inner[0]
        XCTAssertEqual(call["p"] as? String, "/v1/events?x=1")
        XCTAssertEqual(call["h"] as? [String: String], ["authorization": "Bearer pk_test_abc"])
        _ = try await t.get(URL(string: "https://api.example/v1/inbox")!, headers: [:])
        XCTAssertEqual(s.log.filter { $0 == "GET /v1/envelope/key" }.count, 1)
    }

    func testWithoutAServerKeyItCarriesOnPlainAndAKeyThatCannotBeFetchedFailsTheCall() async throws {
        let off = FakeServer()
        off.keyStatus = 404
        let plain = try await transport(off).post(URL(string: "https://api.example/v1/events")!, headers: [:], body: Data("{}".utf8))
        XCTAssertEqual(plain, 202)
        XCTAssertEqual(off.inner[0]["plain"] as? Bool, true)
        let down = FakeServer()
        down.keyStatus = 503
        do {
            _ = try await transport(down).post(URL(string: "https://api.example/v1/events")!, headers: [:], body: Data("{}".utf8))
            XCTFail("should fail")
        } catch {}
        XCTAssertTrue(down.inner.isEmpty)
    }

    func testARefusedEnvelopeFetchesTheKeyAgainAndOtherHostsAreUntouched() async throws {
        let s = FakeServer()
        s.staleOnce = true
        let t = transport(s)
        let (status, _) = try await t.get(URL(string: "https://api.example/v1/me")!, headers: [:])
        XCTAssertEqual(status, 202)
        XCTAssertEqual(s.log, ["GET /v1/envelope/key", "POST /v1/x", "GET /v1/envelope/key", "POST /v1/x"])
        _ = try await t.post(URL(string: "https://elsewhere.example/thing")!, headers: [:], body: Data("{}".utf8))
        XCTAssertEqual(s.inner.last?["plain"] as? Bool, true)
    }
}
