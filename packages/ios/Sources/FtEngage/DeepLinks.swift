import Foundation

/// Where a link wants to take the person: a screen of your app (`route` and `params`) or an address (`url`), with
/// where the link came from. `deferred` is true when the person tapped the link before installing the app.
public struct EngageDeepLink: Sendable, Equatable {
    public var route: String?
    public var params: [String: String]
    public var url: String?
    public var source: String?
    public var campaign: String?
    public var link: String?
    public var deferred: Bool
    public var method: String?
    /// "exact" for a click id or referrer, "probable" for a match by network and OS version.
    public var confidence: String

    public init(route: String? = nil, params: [String: String] = [:], url: String? = nil, source: String? = nil, campaign: String? = nil, link: String? = nil, deferred: Bool = false, method: String? = nil, confidence: String = "exact") {
        self.route = route
        self.params = params
        self.url = url
        self.source = source
        self.campaign = campaign
        self.link = link
        self.deferred = deferred
        self.method = method
        self.confidence = confidence
    }

    static func parse(_ value: Any?, confidence: String?, deferred: Bool? = nil) -> EngageDeepLink? {
        guard let d = value as? [String: Any] else { return nil }
        let route = d["route"] as? String
        let url = d["url"] as? String
        guard route != nil || url != nil else { return nil }
        let params = (d["params"] as? [String: Any])?.mapValues { "\($0)" } ?? [:]
        return EngageDeepLink(route: route, params: params, url: url, source: d["source"] as? String, campaign: d["campaign"] as? String, link: d["link"] as? String,
                              deferred: deferred ?? (d["deferred"] as? Bool ?? false), method: d["method"] as? String, confidence: confidence ?? "exact")
    }
}

final class DeepLinkState: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@MainActor @Sendable (EngageDeepLink) -> Void)?
    private var buffered: EngageDeepLink?
    private var sending = false

    func register(_ h: @escaping @MainActor @Sendable (EngageDeepLink) -> Void) -> EngageDeepLink? {
        lock.lock()
        defer { lock.unlock() }
        handler = h
        let waiting = buffered
        buffered = nil
        return waiting
    }

    func route(_ link: EngageDeepLink) -> (@MainActor @Sendable (EngageDeepLink) -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        if let handler { return handler }
        buffered = link
        return nil
    }

    func begin() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if sending { return false }
        sending = true
        return true
    }

    func end() {
        lock.lock()
        sending = false
        lock.unlock()
    }
}

private struct Seen: Codable { var url: String; var at: Double }
private struct Pending: Codable { var url: String; var at: Double }

extension FtEngage {
    /// Registers the one handler that opens the screen a link points at. Links that arrive before it is registered
    /// are kept (the latest one) and delivered the moment it is. The handler runs on the main actor.
    public nonisolated func onDeepLink(_ handler: @escaping @MainActor @Sendable (EngageDeepLink) -> Void) {
        if let waiting = deepLinks.register(handler) {
            Task { @MainActor in handler(waiting) }
        }
    }

    /// Call with the address your app was opened with (a universal link on your link domain). Links that are not
    /// `https` are ignored. The link is reported once, so a screen turning does not repeat it, and if the network
    /// is down it is kept for up to 24 hours and reported with the next flush.
    public func handleLink(_ url: URL) async {
        guard canCollect, url.scheme?.lowercased() == "https", url.host != nil else { return }
        let key = url.absoluteString
        guard !recentlyDelivered(key) else { return }
        setPending(Pending(url: key, at: now().timeIntervalSince1970))
        if storage.get("registered") == nil {
            await flush(force: true)
        } else {
            await sendPendingLink()
        }
    }

    /// For `application(_:continue:restorationHandler:)` and SwiftUI's `onContinueUserActivity`. Returns true when
    /// the activity was a web link, which is then handled.
    @discardableResult
    public nonisolated func handleUserActivity(_ activity: NSUserActivity) -> Bool {
        guard activity.activityType == NSUserActivityTypeBrowsingWeb, let url = activity.webpageURL else { return false }
        Task { await self.handleLink(url) }
        return true
    }

    func sendPendingLink() async {
        guard let pending = readPending(), deepLinks.begin() else { return }
        defer { deepLinks.end() }
        if now().timeIntervalSince1970 - pending.at > 24 * 3600 {
            setPending(nil)
            return
        }
        guard storage.get("registered") != nil else { return }
        let body: [String: Any] = ["installId": installId, "url": pending.url]
        var status = 0
        var reply: Data?
        if let exchanger = transport as? EngageExchanger {
            guard let (s, d) = try? await exchanger.exchange(apiURL("/v1/attribution/open"), headers: apiHeaders(), body: JSONSerialization.data(withJSONObject: body)) else { return }
            (status, reply) = (s, d)
        } else {
            guard let s = try? await post("/v1/attribution/open", body) else { return }
            status = s
        }
        if status == 429 || status >= 500 || status == 0 { return }
        setPending(nil)
        remember(pending.url)
        guard status == 200, let reply, let json = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any],
              let link = EngageDeepLink.parse(json["deepLinkValue"], confidence: json["confidence"] as? String) else { return }
        await deliver(link)
    }

    func installSourceExchange(_ payload: [String: Any]) async -> (Int, Data?)? {
        if let exchanger = transport as? EngageExchanger {
            guard let (s, d) = try? await exchanger.exchange(apiURL("/v1/attribution/install"), headers: apiHeaders(), body: JSONSerialization.data(withJSONObject: payload)) else { return nil }
            return (s, d)
        }
        guard let s = try? await post("/v1/attribution/install", payload) else { return nil }
        return (s, nil)
    }

    func deliverDeferred(_ reply: Data?) async {
        guard storage.get("deferred_link.done") == nil, let reply, let json = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any],
              let link = EngageDeepLink.parse(json["deepLinkValue"], confidence: json["confidence"] as? String, deferred: true) else { return }
        storage.set("deferred_link.done", "1")
        await deliver(link)
    }

    func deliver(_ link: EngageDeepLink) async {
        guard let handler = deepLinks.route(link) else { return }
        await MainActor.run { handler(link) }
    }

    static func osVersion() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }

    private func apiURL(_ path: String) -> URL {
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + path)!
    }

    private func apiHeaders() -> [String: String] {
        var headers = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        return headers
    }

    private func readPending() -> Pending? {
        storage.get("pending_link").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(Pending.self, from: $0) }
    }

    private func setPending(_ p: Pending?) {
        storage.set("pending_link", p.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) })
    }

    private func seen() -> [Seen] {
        let all = storage.get("deep_links.seen").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([Seen].self, from: $0) } ?? []
        let cutoff = now().timeIntervalSince1970 - 600
        return all.filter { $0.at > cutoff }
    }

    private func recentlyDelivered(_ url: String) -> Bool { seen().contains { $0.url == url } }

    private func remember(_ url: String) {
        var list = seen().filter { $0.url != url }
        list.append(Seen(url: url, at: now().timeIntervalSince1970))
        if list.count > 20 { list.removeFirst(list.count - 20) }
        storage.set("deep_links.seen", (try? JSONEncoder().encode(list)).flatMap { String(data: $0, encoding: .utf8) })
    }
}
