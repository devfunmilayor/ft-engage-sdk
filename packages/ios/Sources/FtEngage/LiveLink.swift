import Foundation

/// A minimal GraphQL-over-WebSocket (graphql-ws) client for one device: subscriptions and mutations on one socket,
/// connected with the public key and install id (or a chat session token), closed when the last operation ends.
public final class LiveLink: @unchecked Sendable {
    private let url: URL
    private let payload: () -> [String: Any]
    private var task: SocketTask?
    private var ready = false
    private var queued: [String] = []
    private var next = 0
    private var handlers: [String: (data: ([String: Any]) -> Void, once: Bool, end: (() -> Void)?)] = [:]
    private let lock = NSLock()

    private let seal: SealPolicy

    public init(url: URL, publicKey: String, installId: String, seal: SealPolicy = SealPolicy(), deviceSecret: String? = nil) {
        self.seal = seal
        self.url = url
        self.payload = {
            var signIn: [String: Any] = ["authorization": "Bearer \(publicKey)", "installId": installId]
            signIn["deviceSecret"] = deviceSecret
            return signIn
        }
    }

    /// Signs in with whatever `payload` returns at connect time, such as a chat session token.
    public init(url: URL, seal: SealPolicy = SealPolicy(), payload: @escaping () -> [String: Any]) {
        self.seal = seal
        self.url = url
        self.payload = payload
    }

    private func raw(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object), let text = String(data: data, encoding: .utf8) else { return }
        lock.lock()
        if ready || object["type"] as? String == "connection_init" || object["type"] as? String == "pong" {
            lock.unlock()
            task?.send(.string(text)) { _ in }
        } else {
            queued.append(text)
            lock.unlock()
        }
    }

    private func open() {
        guard task == nil else { return }
        var request = URLRequest(url: url)
        request.setValue("graphql-transport-ws", forHTTPHeaderField: "Sec-WebSocket-Protocol")
        let t = liveSocketTask(request, seal: seal)
        task = t
        t.resume()
        raw(["type": "connection_init", "payload": payload()])
        receive()
    }

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            guard case .success(.string(let text)) = result,
                  let m = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                if case .failure = result { self.dropped() }
                return
            }
            switch m["type"] as? String {
            case "connection_ack":
                self.lock.lock()
                self.ready = true
                let pending = self.queued
                self.queued = []
                self.lock.unlock()
                for text in pending { self.task?.send(.string(text)) { _ in } }
            case "ping":
                self.raw(["type": "pong"])
            case "next":
                let id = m["id"] as? String ?? ""
                self.lock.lock()
                let h = self.handlers[id]
                self.lock.unlock()
                if let data = (m["payload"] as? [String: Any])?["data"] as? [String: Any] { h?.data(data) }
                if h?.once == true { self.done(id) }
            default: break
            }
            self.receive()
        }
    }

    private func dropped() {
        lock.lock()
        let ends = handlers.values.compactMap(\.end)
        handlers = [:]
        ready = false
        queued = []
        lock.unlock()
        task = nil
        ends.forEach { $0() }
    }

    private func done(_ id: String) {
        lock.lock()
        handlers[id] = nil
        let empty = handlers.isEmpty
        if empty { ready = false }
        lock.unlock()
        if empty {
            task?.cancel(with: .normalClosure, reason: nil)
            task = nil
        }
    }

    private func start(_ query: String, _ variables: [String: Any], once: Bool, end: (() -> Void)? = nil, _ onData: @escaping ([String: Any]) -> Void) -> String {
        lock.lock()
        next += 1
        let id = String(next)
        handlers[id] = (onData, once, end)
        lock.unlock()
        open()
        raw(["id": id, "type": "subscribe", "payload": ["query": query, "variables": variables]])
        return id
    }

    /// Runs a subscription; call the returned closure to stop it. `onEnd` runs if the socket drops.
    public func subscribe(_ query: String, _ variables: [String: Any], onEnd: (() -> Void)? = nil, _ onData: @escaping ([String: Any]) -> Void) -> () -> Void {
        let id = start(query, variables, once: false, end: onEnd, onData)
        return { [weak self] in
            self?.raw(["id": id, "type": "complete"])
            self?.done(id)
        }
    }

    /// Runs a mutation and ignores its answer.
    public func send(_ query: String, _ variables: [String: Any]) {
        _ = start(query, variables, once: true) { _ in }
    }
}
