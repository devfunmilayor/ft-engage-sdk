import CryptoKit
import XCTest
@testable import FtEngage

final class EnvelopeTests: XCTestCase {
    private func vector() throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(envelopeVectorJson.utf8)) as! [String: Any]
    }

    func testSealsExactlyTheBytesTheServerCodeMakesAndOpensItsReply() throws {
        let v = try vector()
        let call = v["call"] as! [String: Any]
        let key = EnvelopeKey(kid: v["kid"] as! String, publicKey: Data(base64Encoded: v["serverPublicKey"] as! String)!)
        let sealed = try sealEnvelope(key: key, method: call["m"] as! String, path: call["p"] as! String, headers: call["h"] as! [String: String], body: nil, nowMs: (call["t"] as! NSNumber).int64Value, privateKey: Data(base64Encoded: v["ephemeralPrivate"] as! String)!, iv: Data(base64Encoded: v["iv"] as! String)!, nonce: v["nonce"] as? String)
        XCTAssertEqual(sealed.envelope["ct"] as? String, (v["request"] as! [String: Any])["ct"] as? String)
        XCTAssertEqual(sealed.envelope["epk"] as? String, v["ephemeralPublic"] as? String)
        let reply = v["reply"] as! [String: Any]
        let answer = try sealed.open(reply["iv"] as! String, reply["ct"] as! String)
        XCTAssertEqual(answer["s"] as? Int, 200)
        XCTAssertEqual((answer["b"] as? [String: Any])?["name"] as? String, "Ada")
    }

    func testFreshCallsDifferAndAreBucketed() throws {
        let v = try vector()
        let key = EnvelopeKey(kid: v["kid"] as! String, publicKey: Data(base64Encoded: v["serverPublicKey"] as! String)!)
        let a = try sealEnvelope(key: key, method: "GET", path: "/v1/me", headers: [:], body: nil, nowMs: 1)
        let b = try sealEnvelope(key: key, method: "GET", path: "/v1/me", headers: [:], body: nil, nowMs: 1)
        XCTAssertNotEqual(a.envelope["epk"] as? String, b.envelope["epk"] as? String)
        XCTAssertEqual(Data(base64Encoded: a.envelope["ct"] as! String)!.count, 256 + 16)
        let reply = v["reply"] as! [String: Any]
        XCTAssertThrowsError(try a.open(reply["iv"] as! String, reply["ct"] as! String))
        XCTAssertEqual(envelopeBucket(5000), 8192)
    }

    func testSealsSocketFramesToExactlyTheBytesTheServerCodeMakes() throws {
        let v = try vector()
        let key = EnvelopeKey(kid: v["kid"] as! String, publicKey: Data(base64Encoded: v["serverPublicKey"] as! String)!)
        let stream = try EnvelopeStream(key: key, privateKey: Data(base64Encoded: v["ephemeralPrivate"] as! String)!)
        let vec = v["stream"] as! [String: Any]
        XCTAssertEqual(stream.hello["epk"] as? String, (vec["hello"] as! [String: Any])["epk"] as? String)
        for f in vec["up"] as! [[String: String]] { XCTAssertEqual(try stream.seal(f["plain"]!), f["frame"]) }
        for f in vec["down"] as! [[String: String]] { XCTAssertEqual(try stream.open(f["frame"]!), f["plain"]) }
    }
}
