import CryptoKit
import Foundation

struct EnvelopeKey: Sendable {
    let kid: String
    let publicKey: Data
}

struct SealedCall {
    let envelope: [String: Any]
    let open: (_ iv: String, _ ct: String) throws -> [String: Any]
}

enum EnvelopeError: Error { case badKey, badReply, unsealedReply, required, keyNotPinned, unsupportedTransport }

private let label = "ft-engage-envelope-v1"

func envelopeBucket(_ length: Int) -> Int {
    var size = 256
    while size < length { size *= 2 }
    return size
}

func envelopePad(_ data: Data) -> Data {
    var out = Data(count: envelopeBucket(data.count + 4))
    let n = UInt32(data.count)
    out.replaceSubrange(0..<4, with: [UInt8(n >> 24), UInt8((n >> 16) & 255), UInt8((n >> 8) & 255), UInt8(n & 255)])
    out.replaceSubrange(4..<(4 + data.count), with: data)
    return out
}

func envelopeUnpad(_ data: Data) -> Data {
    let b = [UInt8](data.prefix(4))
    let n = Int(b[0]) << 24 | Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3])
    return data.subdata(in: 4..<(4 + n))
}

private func jsonText(_ value: String) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return String(data: (try? encoder.encode(value)) ?? Data(), encoding: .utf8) ?? "\"\""
}

func randomBytes(_ n: Int) -> Data {
    var generator = SystemRandomNumberGenerator()
    return Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &generator) })
}

func sealEnvelope(key: EnvelopeKey, method: String, path: String, headers: [String: String], body: Data?, nowMs: Int64, privateKey: Data? = nil, iv: Data? = nil, nonce: String? = nil) throws -> SealedCall {
    guard let server = try? P256.KeyAgreement.PublicKey(x963Representation: key.publicKey) else { throw EnvelopeError.badKey }
    let mine = try privateKey.map { try P256.KeyAgreement.PrivateKey(rawRepresentation: $0) } ?? P256.KeyAgreement.PrivateKey()
    let epk = mine.publicKey.x963Representation.base64EncodedString()
    let secret = try mine.sharedSecretFromKeyAgreement(with: server)
    let n = nonce ?? randomBytes(12).base64EncodedString()
    var json = "{\"m\":\(jsonText(method)),\"p\":\(jsonText(path))"
    if !headers.isEmpty {
        json += ",\"h\":{" + headers.sorted { $0.key < $1.key }.map { "\(jsonText($0.key)):\(jsonText($0.value))" }.joined(separator: ",") + "}"
    }
    if let body, !body.isEmpty, let text = String(data: body, encoding: .utf8), (try? JSONSerialization.jsonObject(with: body, options: .fragmentsAllowed)) != nil {
        json += ",\"b\":\(text)"
    }
    json += ",\"t\":\(nowMs),\"n\":\(jsonText(n))}"
    func derive(_ direction: String) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(label.utf8), sharedInfo: Data("\(key.kid)|\(direction)".utf8), outputByteCount: 32)
    }
    let nonceData = iv ?? randomBytes(12)
    let box = try AES.GCM.seal(envelopePad(Data(json.utf8)), using: derive("req"), nonce: AES.GCM.Nonce(data: nonceData), authenticating: Data("\(label)|req|\(key.kid)|\(epk)".utf8))
    let envelope: [String: Any] = ["v": 1, "kid": key.kid, "epk": epk, "iv": nonceData.base64EncodedString(), "ct": (box.ciphertext + box.tag).base64EncodedString()]
    let open: (String, String) throws -> [String: Any] = { iv, ct in
        guard let ivData = Data(base64Encoded: iv), let raw = Data(base64Encoded: ct), raw.count > 16 else { throw EnvelopeError.badReply }
        let sealed = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: ivData), ciphertext: raw.dropLast(16), tag: raw.suffix(16))
        let clear = try AES.GCM.open(sealed, using: derive("res"), authenticating: Data("\(label)|res|\(key.kid)|\(epk)|\(n)".utf8))
        guard let object = try JSONSerialization.jsonObject(with: envelopeUnpad(clear)) as? [String: Any] else { throw EnvelopeError.badReply }
        return object
    }
    return SealedCall(envelope: envelope, open: open)
}

/// A sealed live socket: say hello with a fresh key, then seal each frame under a key for its direction.
final class EnvelopeStream: @unchecked Sendable {
    let hello: [String: Any]
    private let up: SymmetricKey
    private let down: SymmetricKey
    private let kid: String
    private let epk: String
    private var sent = 0
    private var received = 0
    private let lock = NSLock()

    init(key: EnvelopeKey, privateKey: Data? = nil) throws {
        guard let server = try? P256.KeyAgreement.PublicKey(x963Representation: key.publicKey) else { throw EnvelopeError.badKey }
        let mine = try privateKey.map { try P256.KeyAgreement.PrivateKey(rawRepresentation: $0) } ?? P256.KeyAgreement.PrivateKey()
        let secret = try mine.sharedSecretFromKeyAgreement(with: server)
        func derive(_ d: String) -> SymmetricKey {
            secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("ft-engage-envelope-v1".utf8), sharedInfo: Data("\(key.kid)|\(d)".utf8), outputByteCount: 32)
        }
        kid = key.kid
        epk = mine.publicKey.x963Representation.base64EncodedString()
        up = derive("ws-up")
        down = derive("ws-down")
        hello = ["t": "hello", "v": 1, "kid": key.kid, "epk": epk]
    }

    private func iv(_ n: Int) -> AES.GCM.Nonce {
        var bytes = Data(count: 12)
        for i in 0..<8 { bytes[11 - i] = UInt8((n >> (8 * i)) & 255) }
        return try! AES.GCM.Nonce(data: bytes)
    }

    func seal(_ message: String) throws -> String {
        lock.lock()
        let n = sent
        sent += 1
        lock.unlock()
        let box = try AES.GCM.seal(envelopePad(Data(message.utf8)), using: up, nonce: iv(n), authenticating: Data("ft-engage-envelope-v1|ws-up|\(kid)|\(epk)|\(n)".utf8))
        return (box.ciphertext + box.tag).base64EncodedString()
    }

    func open(_ frame: String) throws -> String {
        lock.lock()
        let n = received
        received += 1
        lock.unlock()
        guard let raw = Data(base64Encoded: frame), raw.count > 16 else { throw EnvelopeError.badReply }
        let box = try AES.GCM.SealedBox(nonce: iv(n), ciphertext: raw.dropLast(16), tag: raw.suffix(16))
        let clear = try AES.GCM.open(box, using: down, authenticating: Data("ft-engage-envelope-v1|ws-down|\(kid)|\(epk)|\(n)".utf8))
        return String(decoding: envelopeUnpad(clear), as: UTF8.self)
    }
}
