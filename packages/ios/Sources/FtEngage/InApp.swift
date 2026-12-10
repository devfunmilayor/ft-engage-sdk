import Foundation

public enum InAppLayout: String, Sendable { case modal, banner }
public enum InAppPosition: String, Sendable { case top, center, bottom }
public enum InAppPart: String, Sendable, CaseIterable { case image, title, body, button }

/// A message to show inside the app, as the server sent it.
public struct InAppMessage: Sendable, Equatable {
    public let id: String
    public let triggerEvent: String
    public let triggerScreen: String?
    public let layout: InAppLayout
    public let position: InAppPosition
    public let parts: [InAppPart]
    public let title: String
    public let body: String
    public let buttonLabel: String?
    public let actionUrl: String?
    public let imageUrl: URL?
    public let delay: TimeInterval
    public let maxShows: Int
    public let minHoursBetween: Int
    public let updatedAt: Date?
    public let direct: Bool
    /// Higher shows first when several messages match (0 to 100).
    public let priority: Int
    /// This person is in the holdout: the message is never shown, and the server is told it was held back.
    public let holdout: Bool
    /// The version 2 design, when the server sent one this SDK can draw. The plain fields above are always set.
    public let design: InAppDesign?

    /// Reads one message from the feed, or nil when it is not well formed.
    public static func parse(_ raw: Any) -> InAppMessage? {
        guard let j = raw as? [String: Any], let id = j["id"] as? String, let trigger = j["trigger"] as? [String: Any],
              let event = trigger["event"] as? String, let title = j["title"] as? String, let body = j["body"] as? String else { return nil }
        let layout: InAppLayout = j["layout"] as? String == "banner" ? .banner : .modal
        let image = (j["imageUrl"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && ($0.host ?? "").isEmpty == false ? $0 : nil }
        let label = (j["buttonLabel"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let order = (j["blocks"] as? [String])?.compactMap(InAppPart.init(rawValue:)) ?? InAppPart.allCases
        var parts = order.filter { ($0 != .image || image != nil) && ($0 != .button || label != nil) }
        for p in [InAppPart.title, .body] where !parts.contains(p) { parts.append(p) }
        let position = (j["position"] as? String).flatMap(InAppPosition.init(rawValue:)) ?? (layout == .modal ? .center : .top)
        func int(_ k: String, _ lo: Int, _ hi: Int, _ fallback: Int) -> Int { (j[k] as? Int).map { min(hi, max(lo, $0)) } ?? fallback }
        let updated = (j["updatedAt"] as? String).flatMap { ISO8601DateFormatter.engage.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
        return InAppMessage(
            id: id, triggerEvent: event, triggerScreen: trigger["screen"] as? String, layout: layout, position: position, parts: parts,
            title: title, body: body, buttonLabel: label, actionUrl: j["actionUrl"] as? String, imageUrl: image,
            delay: TimeInterval(int("delaySeconds", 0, 60, 0)), maxShows: int("maxShows", 1, 20, 1), minHoursBetween: int("minHoursBetween", 0, 720, 24),
            updatedAt: updated, direct: j["direct"] as? Bool == true,
            priority: int("priority", 0, 100, 50), holdout: j["holdout"] as? Bool == true, design: InAppDesign.parse(j["design"])
        )
    }
}

/// Decides on the device which in-app message to show and when, the same way on every platform. Live messages
/// are kept on the device so they still appear offline. Only one message is on screen at a time.
public final class InAppEngine: @unchecked Sendable {
    private let lock = NSLock()
    private let storage: EngageStorage
    private let now: @Sendable () -> Date
    private let deliver: @Sendable (@escaping @Sendable () -> Void) -> Void
    private var report: @Sendable (String, [String: String]) -> Void = { _, _ in }
    private var fetcher: @Sendable () async -> String? = { nil }
    private var list: [InAppMessage] = []
    private var history: [String: (shows: Int, last: Date)] = [:]
    private var onScreen: String?
    private var clickedOnScreen = false
    private var held: Set<String> = []
    private var waiting = false
    private var fetchedAt: Date?
    private var listeners: [UUID: @Sendable (InAppMessage) -> Void] = [:]
    public var refreshEvery: TimeInterval = 300

    public init(storage: EngageStorage, now: @escaping @Sendable () -> Date, deliver: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = { work in DispatchQueue.main.async(execute: work) }) {
        self.storage = storage
        self.now = now
        self.deliver = deliver
        load()
    }

    func bind(report: @escaping @Sendable (String, [String: String]) -> Void, fetch: @escaping @Sendable () async -> String?) {
        lock.withLock {
            self.report = report
            self.fetcher = fetch
        }
    }

    public var messages: [InAppMessage] { lock.withLock { list } }

    private func load() {
        list = Self.parseFeed(storage.get("inapp.messages")) ?? []
        if let data = storage.get("inapp.held")?.data(using: .utf8), let ids = try? JSONSerialization.jsonObject(with: data) as? [String] { held = Set(ids) }
        if let data = storage.get("inapp.history")?.data(using: .utf8), let saved = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Double]] {
            history = saved.compactMapValues { v in v["shows"].flatMap { s in v["last"].map { (Int(s), Date(timeIntervalSince1970: $0)) } } }
        }
    }

    static func parseFeed(_ body: String?) -> [InAppMessage]? {
        guard let data = body?.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["messages"] as? [Any] else { return nil }
        return raw.compactMap(InAppMessage.parse)
    }

    /// Fetches the live messages, at most once per `refreshEvery` unless forced.
    public func refresh(force: Bool = false) async {
        let (go, fetch): (Bool, @Sendable () async -> String?) = lock.withLock {
            let t = now()
            if !force, let last = fetchedAt, t.timeIntervalSince(last) < refreshEvery { return (false, fetcher) }
            fetchedAt = t
            return (true, fetcher)
        }
        guard go, let body = await fetch(), let parsed = Self.parseFeed(body) else { return }
        lock.withLock { list = parsed }
        storage.set("inapp.messages", body)
        offerDirect()
    }

    /// Called with every tracked event. Offers at most one matching message: the highest priority, then the most
    /// recently updated. A message the person is held back from is reported once and never shown.
    public func onEvent(_ name: String, screen: String?) {
        var newlyHeld: [(id: String, send: @Sendable (String, [String: String]) -> Void)] = []
        let pick: InAppMessage? = lock.withLock {
            guard !name.hasPrefix("inapp."), onScreen == nil, !waiting else { return nil }
            let t = now()
            let found = list.filter { $0.triggerEvent == name && ($0.triggerScreen == nil || $0.triggerScreen == screen) && allowed($0, t) }
                .sorted { $0.priority != $1.priority ? $0.priority > $1.priority : ($0.updatedAt ?? t) > ($1.updatedAt ?? t) }
            var chosen: InAppMessage?
            for m in found {
                if m.holdout {
                    if held.insert(m.id).inserted { newlyHeld.append((m.id, report)) }
                    continue
                }
                chosen = m
                break
            }
            if !newlyHeld.isEmpty { storage.set("inapp.held", (try? JSONSerialization.data(withJSONObject: Array(held).sorted())).flatMap { String(data: $0, encoding: .utf8) }) }
            if chosen != nil { waiting = true }
            return chosen
        }
        for h in newlyHeld { h.send("inapp.held", ["message": h.id]) }
        guard let pick else { return }
        let go: @Sendable () -> Void = { [weak self] in
            guard let self else { return }
            let ready = self.lock.withLock { () -> Bool in
                self.waiting = false
                return self.onScreen == nil
            }
            if ready { self.offer(pick) }
        }
        if pick.delay > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + pick.delay) { go() } } else { go() }
    }

    /// Listen for messages to draw. Returns a function that stops listening.
    @discardableResult
    public func subscribe(_ listener: @escaping @Sendable (InAppMessage) -> Void) -> () -> Void {
        let id = UUID()
        lock.withLock { listeners[id] = listener }
        return { [weak self] in self?.lock.withLock { self?.listeners[id] = nil } }
    }

    public func shown(_ m: InAppMessage) {
        let (saved, send) = lock.withLock { () -> (String, @Sendable (String, [String: String]) -> Void) in
            let seen = history[m.id]
            history[m.id] = ((seen?.shows ?? 0) + 1, now())
            let plain = history.mapValues { ["shows": Double($0.shows), "last": $0.last.timeIntervalSince1970] }
            let data = (try? JSONSerialization.data(withJSONObject: plain)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            return (data, report)
        }
        storage.set("inapp.history", saved)
        send("inapp.shown", ["message": m.id])
    }

    /// The person tapped through. With `closing: false` the message stays on screen (a page turn, a copied code) and
    /// the click is still counted once; `released` frees the slot later.
    public func clicked(_ m: InAppMessage, closing: Bool = true) {
        if closing {
            close("inapp.clicked", m)
            return
        }
        let send: (@Sendable (String, [String: String]) -> Void)? = lock.withLock {
            guard onScreen == m.id, !clickedOnScreen else { return nil }
            clickedOnScreen = true
            return report
        }
        send?("inapp.clicked", ["message": m.id])
    }

    public func dismissed(_ m: InAppMessage) { close("inapp.dismissed", m) }

    /// The message left the screen after its click was already counted.
    public func released(_ m: InAppMessage) {
        lock.withLock { if onScreen == m.id { onScreen = nil; clickedOnScreen = false } }
    }

    /// Records something the person did inside a message, such as a rating or a button's event.
    public func event(_ name: String, _ m: InAppMessage, _ props: [String: String] = [:]) {
        let send = lock.withLock { report }
        send(name, props.merging(["message": m.id]) { $1 })
    }

    public func forget() {
        lock.withLock {
            list = []
            history = [:]
            held = []
            onScreen = nil
            clickedOnScreen = false
        }
        storage.set("inapp.held", nil)
        storage.set("inapp.messages", nil)
        storage.set("inapp.history", nil)
    }

    private func close(_ name: String, _ m: InAppMessage) {
        let (send, already) = lock.withLock { () -> (@Sendable (String, [String: String]) -> Void, Bool) in
            let counted = clickedOnScreen && onScreen == m.id
            if onScreen == m.id {
                onScreen = nil
                clickedOnScreen = false
            }
            return (report, counted)
        }
        if !already || name != "inapp.clicked" { send(name, ["message": m.id]) }
    }

    private func allowed(_ m: InAppMessage, _ t: Date) -> Bool {
        guard let seen = history[m.id] else { return true }
        if seen.shows >= m.maxShows { return false }
        return t.timeIntervalSince(seen.last) >= Double(m.minHoursBetween) * 3600
    }

    /// Shows Edge AI help for the error the person keeps hitting, built on the device so it works offline. Each kind of
    /// help shows at most once a day.
    public func offerHelp(code: String, help: HelpText) {
        let id = "help_\(code)"
        let ok: Bool = lock.withLock {
            guard onScreen == nil, !waiting else { return false }
            if let seen = history[id], now().timeIntervalSince(seen.last) < 24 * 3600 { return false }
            return true
        }
        guard ok else { return }
        offer(InAppMessage(
            id: id, triggerEvent: "ui.struggle", triggerScreen: nil, layout: .banner, position: .bottom, parts: [.title, .body],
            title: help.title, body: help.body, buttonLabel: nil, actionUrl: nil, imageUrl: nil, delay: 0, maxShows: 1,
            minHoursBetween: 24, updatedAt: nil, direct: false, priority: 50, holdout: false, design: nil
        ))
    }

    private func offerDirect() {
        let pick: InAppMessage? = lock.withLock {
            guard onScreen == nil, !waiting else { return nil }
            let t = now()
            return list.first { $0.direct && allowed($0, t) }
        }
        if let pick { offer(pick) }
    }

    private func offer(_ m: InAppMessage) {
        let targets: [@Sendable (InAppMessage) -> Void] = lock.withLock {
            guard !listeners.isEmpty else { return [] }
            onScreen = m.id
            clickedOnScreen = false
            return Array(listeners.values)
        }
        for listener in targets { deliver { listener(m) } }
    }
}
