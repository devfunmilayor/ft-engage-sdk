import Foundation

/// A minimal GraphQL-over-WebSocket (graphql-ws) client for one device: subscriptions and mutations on one socket,
/// connected with the public key and install id, closed when the last operation ends.
public final class LiveLink: @unchecked Sendable {
    private let url: URL
    private let publicKey: String
    private let installId: String
    private var task: URLSessionWebSocketTask?
    private var ready = false
    private var queued: [String] = []
    private var next = 0
    private var handlers: [String: (data: ([String: Any]) -> Void, once: Bool)] = [:]
    private let lock = NSLock()

    public init(url: URL, publicKey: String, installId: String) {
        self.url = url
        self.publicKey = publicKey
        self.installId = installId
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
        let t = URLSession.shared.webSocketTask(with: request)
        task = t
        t.resume()
        raw(["type": "connection_init", "payload": ["authorization": "Bearer \(publicKey)", "installId": installId]])
        receive()
    }

    private func receive() {
        task?.receive { [weak self] result in
            guard let self, case .success(.string(let text)) = result,
                  let m = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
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

    private func start(_ query: String, _ variables: [String: Any], once: Bool, _ onData: @escaping ([String: Any]) -> Void) -> String {
        lock.lock()
        next += 1
        let id = String(next)
        handlers[id] = (onData, once)
        lock.unlock()
        open()
        raw(["id": id, "type": "subscribe", "payload": ["query": query, "variables": variables]])
        return id
    }

    /// Runs a subscription; call the returned closure to stop it.
    public func subscribe(_ query: String, _ variables: [String: Any], _ onData: @escaping ([String: Any]) -> Void) -> () -> Void {
        let id = start(query, variables, once: false, onData)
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
