import Foundation

/// The few things the SDK's live sockets use from a websocket task, so a sealed one can stand in for the plain one.
protocol SocketTask: AnyObject, Sendable {
    func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void)
    func receive(completionHandler: @escaping @Sendable (Result<URLSessionWebSocketTask.Message, Error>) -> Void)
    func resume()
    func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?)
}

extension URLSessionWebSocketTask: SocketTask {}

enum LiveKeys {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: EnvelopeKey] = [:]

    /// The server's public key for this host, or nil when it has none. A failure throws; it is never sent plain.
    private static func cached(_ key: String) -> EnvelopeKey? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    private static func remember(_ key: String, _ value: EnvelopeKey) {
        lock.lock()
        defer { lock.unlock() }
        cache[key] = value
    }

    /// With a `policy` that requires sealing, no key or an unpinned key is a failure too.
    static func load(for socket: URL, policy: SealPolicy) async throws -> EnvelopeKey? {
        let key = try await fetch(for: socket)
        try accept(key, policy: policy)
        return key
    }

    static func accept(_ key: EnvelopeKey?, policy: SealPolicy) throws {
        if let key { try policy.check(key.publicKey) } else if policy.isRequired { throw EnvelopeError.required }
    }

    private static func fetch(for socket: URL) async throws -> EnvelopeKey? {
        var parts = URLComponents(url: socket, resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "wss" ? "https" : "http"
        parts.path = "/v1/envelope/key"
        parts.query = nil
        let url = parts.url!
        if let known = cached(url.absoluteString) { return known }
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200, let j = try JSONSerialization.jsonObject(with: data) as? [String: Any], let kid = j["kid"] as? String, let b64 = j["publicKey"] as? String, let pub = Data(base64Encoded: b64) else { throw EnvelopeError.badKey }
        let key = EnvelopeKey(kid: kid, publicKey: pub)
        remember(url.absoluteString, key)
        return key
    }
}

/// Wraps a websocket task: says hello with a fresh key when the server has one, then seals every frame both ways.
final class SealedWebSocketTask: SocketTask, @unchecked Sendable {
    private let inner: URLSessionWebSocketTask
    private let load: @Sendable () async throws -> EnvelopeKey?
    private let lock = NSLock()
    private var stream: EnvelopeStream?
    private var ready = false
    private var failed = false
    private var queue: [(URLSessionWebSocketTask.Message, @Sendable (Error?) -> Void)] = []
    private var waiting: [@Sendable (Result<URLSessionWebSocketTask.Message, Error>) -> Void] = []
    private var inbox: [Result<URLSessionWebSocketTask.Message, Error>] = []

    init(_ inner: URLSessionWebSocketTask, load: @escaping @Sendable () async throws -> EnvelopeKey?) {
        self.inner = inner
        self.load = load
    }

    func resume() {
        inner.resume()
        Task {
            do {
                if let key = try await load() {
                    let s = try EnvelopeStream(key: key)
                    stream = s
                    let hello = String(data: try JSONSerialization.data(withJSONObject: s.hello), encoding: .utf8)!
                    inner.send(.string(hello)) { _ in }
                    pump(handshake: true)
                } else {
                    becomeReady()
                    pump(handshake: false)
                }
            } catch {
                fail(error)
            }
        }
    }

    private func pump(handshake: Bool) {
        inner.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let e): self.fail(e)
            case .success(let message):
                if handshake { self.becomeReady() } else { self.deliver(.success(message)) }
                if handshake {
                    self.pump(handshake: false)
                    return
                }
                self.pump(handshake: false)
            }
        }
    }

    private func becomeReady() {
        lock.lock()
        ready = true
        let pending = queue
        queue = []
        lock.unlock()
        for (m, done) in pending { send(m, completionHandler: done) }
    }

    private func deliver(_ result: Result<URLSessionWebSocketTask.Message, Error>) {
        var out = result
        if let s = stream, case .success(let message) = result {
            do {
                guard case .string(let frame) = message else { throw EnvelopeError.badReply }
                out = .success(.string(try s.open(frame)))
            } catch {
                inner.cancel(with: .protocolError, reason: nil)
                out = .failure(error)
            }
        }
        lock.lock()
        if let h = waiting.first {
            waiting.removeFirst()
            lock.unlock()
            h(out)
        } else {
            inbox.append(out)
            lock.unlock()
        }
    }

    private func fail(_ error: Error) {
        lock.lock()
        failed = true
        let handlers = waiting
        waiting = []
        lock.unlock()
        inner.cancel(with: .goingAway, reason: nil)
        handlers.forEach { $0(.failure(error)) }
    }

    func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
        lock.lock()
        if !ready {
            queue.append((message, completionHandler))
            lock.unlock()
            return
        }
        lock.unlock()
        guard let s = stream else { return inner.send(message, completionHandler: completionHandler) }
        // A sealed socket never falls back to sending a frame as it is.
        do {
            guard case .string(let text) = message else { throw EnvelopeError.badReply }
            inner.send(.string(try s.seal(text)), completionHandler: completionHandler)
        } catch {
            completionHandler(error)
        }
    }

    func receive(completionHandler: @escaping @Sendable (Result<URLSessionWebSocketTask.Message, Error>) -> Void) {
        lock.lock()
        if !inbox.isEmpty {
            let next = inbox.removeFirst()
            lock.unlock()
            completionHandler(next)
        } else {
            waiting.append(completionHandler)
            lock.unlock()
        }
    }

    func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        inner.cancel(with: closeCode, reason: reason)
    }
}

func liveSocketTask(_ request: URLRequest, seal: SealPolicy = SealPolicy()) -> SocketTask {
    let task = URLSession.shared.webSocketTask(with: request)
    guard let url = request.url else { return task }
    return SealedWebSocketTask(task) { try await LiveKeys.load(for: url, policy: seal) }
}
