import Foundation

actor EnvelopeKeys {
    private var loaded: (key: EnvelopeKey, skew: Int64)?
    private var off = false

    func current(fresh: Bool, fetch: () async throws -> (Int, Data)) async throws -> (key: EnvelopeKey, skew: Int64)? {
        if off { return nil }
        if !fresh, let loaded { return loaded }
        let (status, data) = try await fetch()
        if status == 404 {
            off = true
            return nil
        }
        guard status == 200, let j = try JSONSerialization.jsonObject(with: data) as? [String: Any], let kid = j["kid"] as? String, let b64 = j["publicKey"] as? String, let pub = Data(base64Encoded: b64) else { throw EnvelopeError.badKey }
        let server = (j["now"] as? NSNumber)?.int64Value
        let skew = server.map { $0 - Int64(Date().timeIntervalSince1970 * 1000) } ?? 0
        let value = (key: EnvelopeKey(kid: kid, publicKey: pub), skew: skew)
        loaded = value
        return value
    }
}

/// Sends every call to the API sealed through one endpoint. Falls back to plain calls only when the server has no key;
/// a key that cannot be fetched fails the call so nothing is sent plain by accident.
public struct SealedTransport: EngageTransport, EngageReader, EngageExchanger {
    typealias Inner = EngageTransport & EngageReader & EngageExchanger
    let inner: Inner
    let endpoint: URL
    let keys = EnvelopeKeys()

    init(inner: Inner, endpoint: URL) {
        self.inner = inner
        self.endpoint = endpoint
    }

    public init(endpoint: URL) {
        self.init(inner: URLSessionTransport(), endpoint: endpoint)
    }

    private func url(_ path: String) -> URL { URL(string: endpoint.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path)! }

    private func mine(_ target: URL) -> Bool { target.host == endpoint.host && target.port == endpoint.port }

    func run(_ method: String, _ target: URL, headers: [String: String], body: Data?, retried: Bool = false) async throws -> (Int, Data) {
        guard mine(target) else {
            return method == "GET" ? try await inner.get(target, headers: headers) : try await inner.exchange(target, headers: headers, body: body ?? Data())
        }
        let keyUrl = url("/v1/envelope/key")
        guard let k = try await keys.current(fresh: retried, fetch: { try await inner.get(keyUrl, headers: [:]) }) else {
            return method == "GET" ? try await inner.get(target, headers: headers) : try await inner.exchange(target, headers: headers, body: body ?? Data())
        }
        let path = target.query.map { "\(target.path)?\($0)" } ?? target.path
        var plain = headers
        plain = plain.filter { $0.key.lowercased() != "content-type" }
        plain = Dictionary(uniqueKeysWithValues: plain.map { ($0.key.lowercased(), $0.value) })
        let sealed = try sealEnvelope(key: k.key, method: method, path: path, headers: plain, body: body, nowMs: Int64(Date().timeIntervalSince1970 * 1000) + k.skew)
        let wireBody = try JSONSerialization.data(withJSONObject: sealed.envelope)
        let (status, data) = try await inner.exchange(url("/v1/x"), headers: ["content-type": "application/json"], body: wireBody)
        let wire = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard status == 200, let iv = wire["iv"] as? String, let ct = wire["ct"] as? String else {
            if !retried, let code = wire["error"] as? String, code == "stale_request" || code == "invalid_envelope" {
                return try await run(method, target, headers: headers, body: body, retried: true)
            }
            return (status, data)
        }
        let answer = try sealed.open(iv, ct)
        let bodyData = try JSONSerialization.data(withJSONObject: answer["b"] ?? [String: Any]())
        let text = (answer["x"] as? String) ?? String(data: bodyData, encoding: .utf8) ?? "{}"
        return ((answer["s"] as? NSNumber)?.intValue ?? 0, Data(text.utf8))
    }

    public func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        try await run("POST", url, headers: headers, body: body).0
    }

    public func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
        try await run("POST", url, headers: headers, body: body)
    }

    public func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
        try await run("GET", url, headers: headers, body: nil)
    }
}

public struct SealedChatHttp: ChatHttp {
    let plain: ChatHttp
    let sealed: SealedTransport

    public init(endpoint: URL, plain: ChatHttp = URLSessionChatHttp()) {
        self.plain = plain
        self.sealed = SealedTransport(endpoint: endpoint)
    }

    public func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        guard method == "GET" || method == "POST" else { return try await plain.send(method, url, headers: headers, body: body) }
        return try await sealed.run(method, url, headers: headers, body: body)
    }

    public func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        try await plain.put(url, headers: headers, body: body)
    }
}
