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
    /// The place inside your screens this message fills, instead of showing over the app.
    public var slot: String?
    /// Not a promotion: never held back, and not counted towards the daily pop-up limit.
    public var essential: Bool = false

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
        let slot = (j["slot"] as? String).flatMap { InAppEngine.isSlotId($0) ? $0 : nil }
        var message = InAppMessage(
            id: id, triggerEvent: event, triggerScreen: trigger["screen"] as? String, layout: layout, position: position, parts: parts,
            title: title, body: body, buttonLabel: label, actionUrl: j["actionUrl"] as? String, imageUrl: image,
            delay: TimeInterval(int("delaySeconds", 0, 60, 0)), maxShows: int("maxShows", 1, 20, 1), minHoursBetween: int("minHoursBetween", 0, 720, 24),
            updatedAt: updated, direct: j["direct"] as? Bool == true,
            priority: int("priority", 0, 100, 50), holdout: j["holdout"] as? Bool == true, design: InAppDesign.parse(j["design"]), slot: slot
        )
        message.essential = j["essential"] as? Bool == true
        return message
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
    private var changes: [UUID: @Sendable () -> Void] = [:]
    /// Slot messages the person closed. They are not offered again.
    private var gone: Set<String> = []
    /// The session in which each slot message was last counted as shown.
    private var viewed: [String: String] = [:]
    private var session: String?
    private var consented = true
    private var turn = 0
    private var calm: InAppCalm
    private var showing: InAppMessage?
    private var withdrawals: [UUID: @Sendable (InAppMessage) -> Void] = [:]

    public init(storage: EngageStorage, now: @escaping @Sendable () -> Date, deliver: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = { work in DispatchQueue.main.async(execute: work) }) {
        self.storage = storage
        self.now = now
        self.deliver = deliver
        self.calm = InAppCalm(storage: storage, now: now)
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
        if let data = storage.get("inapp.gone")?.data(using: .utf8), let ids = try? JSONSerialization.jsonObject(with: data) as? [String] { gone = Set(ids) }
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
        let (go, mine, fetch): (Bool, Int, @Sendable () async -> String?) = lock.withLock {
            let t = now()
            if !force, let last = fetchedAt, t.timeIntervalSince(last) < refreshEvery { return (false, turn, fetcher) }
            fetchedAt = t
            turn += 1
            return (true, turn, fetcher)
        }
        guard go, let body = await fetch(), let parsed = Self.parseFeed(body) else { return }
        // An answer that arrives after a newer request's is out of date.
        let current = lock.withLock {
            guard mine == turn else { return false }
            list = parsed
            calm.read(body)
            return true
        }
        guard current else { return }
        storage.set("inapp.messages", body)
        changed()
        offerDirect()
    }

    /// Called with every tracked event. Offers at most one matching message: the highest priority, then the most
    /// recently updated. A message the person is held back from is reported once and never shown.
    public func onEvent(_ name: String, screen: String?) {
        var newlyHeld: [(id: String, send: @Sendable (String, [String: String]) -> Void)] = []
        if let screen { screenChanged(screen) }
        if name.hasPrefix("inapp.") { return }
        if lock.withLock({ calm.note(name) }) { changed() }
        let pick: InAppMessage? = lock.withLock {
            guard onScreen == nil, !waiting else { return nil }
            let t = now()
            let found = list.filter { $0.slot == nil && $0.triggerEvent == name && ($0.triggerScreen == nil || $0.triggerScreen == screen) && allowed($0, t) }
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
                return self.onScreen == nil && self.calm.allowsPopup(essential: pick.essential)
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

    /// Screens where nothing shows, besides those marked in the console. Use the names you report as screens.
    public func setSensitiveScreens(_ screens: Set<String>) {
        quieten { $0.appScreens = screens }
    }

    /// The person is now on `name`.
    public func screenChanged(_ name: String) {
        quieten { $0.screen = name }
    }

    /// A payment just failed: promotions wait if the console says so.
    public func paymentFailed() {
        lock.withLock { calm.paymentFailed() }
        changed()
    }

    /// Listen for a message on screen that must be taken down, because the person reached a marked screen.
    @discardableResult
    public func onWithdraw(_ listener: @escaping @Sendable (InAppMessage) -> Void) -> () -> Void {
        let id = UUID()
        lock.withLock { withdrawals[id] = listener }
        return { [weak self] in self?.lock.withLock { self?.withdrawals[id] = nil } }
    }

    private func quieten(_ change: (inout InAppCalm) -> Void) {
        let (flipped, gone, targets) = lock.withLock { () -> (Bool, InAppMessage?, [@Sendable (InAppMessage) -> Void]) in
            let was = calm.sensitive
            change(&calm)
            var gone: InAppMessage?
            if calm.sensitive && !was {
                gone = showing
                if gone != nil {
                    showing = nil
                    onScreen = nil
                    clickedOnScreen = false
                }
            }
            return (was != calm.sensitive, gone, Array(withdrawals.values))
        }
        if let gone { for listener in targets { deliver { listener(gone) } } }
        if flipped { changed() }
    }

    public func shown(_ m: InAppMessage) {
        let (saved, send) = lock.withLock { () -> (String, @Sendable (String, [String: String]) -> Void) in
            if !m.essential && m.slot == nil { calm.popupShown() }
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
        lock.withLock { if onScreen == m.id { onScreen = nil; showing = nil; clickedOnScreen = false } }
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
            gone = []
            viewed = [:]
            onScreen = nil
            showing = nil
            clickedOnScreen = false
            calm.forget()
        }
        storage.set("inapp.gone", nil)
        storage.set("inapp.held", nil)
        storage.set("inapp.messages", nil)
        storage.set("inapp.history", nil)
        changed()
    }

    /// An id a slot can have: up to 40 lower-case letters, digits and underscores, starting with a letter.
    public static func isSlotId(_ id: String) -> Bool {
        id.utf8.count <= 40 && (id.utf8.first.map { (97...122).contains($0) } ?? false)
            && id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }

    /// Called when the messages change, for what stays on screen such as a slot. Returns a function that stops it.
    @discardableResult
    public func onChange(_ listener: @escaping @Sendable () -> Void) -> () -> Void {
        let id = UUID()
        lock.withLock { changes[id] = listener }
        return { [weak self] in self?.lock.withLock { self?.changes[id] = nil } }
    }

    /// The message that fills `slot` now: the highest priority one the person has not closed, ties going to the most
    /// recently updated. It has no trigger or show limit. Held-back messages are reported once and passed over.
    public func slotMessage(_ slot: String) -> InAppMessage? {
        var newlyHeld: [String] = []
        let (found, send): (InAppMessage?, @Sendable (String, [String: String]) -> Void) = lock.withLock {
            guard consented else { return (nil, report) }
            let matching = list
                .filter { m in
                    m.slot == slot && !gone.contains(m.id) && calm.allowsSlot(essential: m.essential) && (m.design.map { !$0.pages.isEmpty && ($0.layout == .banner || $0.layout == .carousel) } ?? false)
                }
                .sorted { $0.priority != $1.priority ? $0.priority > $1.priority : ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
            for m in matching {
                if !m.holdout { return (m, report) }
                if held.insert(m.id).inserted { newlyHeld.append(m.id) }
            }
            return (nil, report)
        }
        if !newlyHeld.isEmpty {
            save("inapp.held", lock.withLock { held })
            for id in newlyHeld { send("inapp.held", ["message": id]) }
        }
        return found
    }

    /// A slot's message came into view: counted once per session for each message.
    public func slotShown(_ m: InAppMessage) {
        let send: (@Sendable (String, [String: String]) -> Void)? = lock.withLock {
            let now = session ?? ""
            if viewed[m.id] == now { return nil }
            viewed[m.id] = now
            return report
        }
        send?("inapp.shown", ["message": m.id])
    }

    /// A tap inside a slot's message.
    func slotTapped(_ m: InAppMessage, button: String? = nil) {
        var props = ["message": m.id]
        props["button"] = button.map { String($0.prefix(60)) }
        lock.withLock { report }("inapp.clicked", props)
    }

    /// A slot's message was closed: it is not offered again. `tapped` when a tap was already reported.
    public func slotClosed(_ m: InAppMessage, tapped: Bool = false) {
        let (send, ids) = lock.withLock { () -> (@Sendable (String, [String: String]) -> Void, Set<String>) in
            gone.insert(m.id)
            return (report, gone)
        }
        save("inapp.gone", ids)
        if !tapped { send("inapp.dismissed", ["message": m.id]) }
        changed()
    }

    func setSession(_ id: String) { lock.withLock { session = id } }

    /// False while consent is required and not granted: a slot then draws nothing.
    func setConsented(_ value: Bool) {
        let differs = lock.withLock { () -> Bool in
            defer { consented = value }
            return consented != value
        }
        if differs { changed() }
    }

    private func changed() {
        let targets = lock.withLock { Array(changes.values) }
        for listener in targets { deliver { listener() } }
    }

    private func save(_ key: String, _ ids: Set<String>) {
        storage.set(key, (try? JSONSerialization.data(withJSONObject: ids.sorted())).flatMap { String(data: $0, encoding: .utf8) })
    }

    private func close(_ name: String, _ m: InAppMessage) {
        let (send, already) = lock.withLock { () -> (@Sendable (String, [String: String]) -> Void, Bool) in
            let counted = clickedOnScreen && onScreen == m.id
            if onScreen == m.id {
                onScreen = nil
                showing = nil
                clickedOnScreen = false
            }
            return (report, counted)
        }
        if !already || name != "inapp.clicked" { send(name, ["message": m.id]) }
    }

    private func allowed(_ m: InAppMessage, _ t: Date) -> Bool {
        if m.slot == nil && !calm.allowsPopup(essential: m.essential) { return false }
        guard let seen = history[m.id] else { return true }
        if seen.shows >= m.maxShows { return false }
        return t.timeIntervalSince(seen.last) >= Double(m.minHoursBetween) * 3600
    }

    /// Shows Edge AI help for the error the person keeps hitting, built on the device so it works offline. Each kind of
    /// help shows at most once a day.
    public func offerHelp(code: String, help: HelpText) {
        let id = "help_\(code)"
        let ok: Bool = lock.withLock {
            guard onScreen == nil, !waiting, !calm.sensitive else { return false }
            if let seen = history[id], now().timeIntervalSince(seen.last) < 24 * 3600 { return false }
            return true
        }
        guard ok else { return }
        var note = InAppMessage(
            id: id, triggerEvent: "ui.struggle", triggerScreen: nil, layout: .banner, position: .bottom, parts: [.title, .body],
            title: help.title, body: help.body, buttonLabel: nil, actionUrl: nil, imageUrl: nil, delay: 0, maxShows: 1,
            minHoursBetween: 24, updatedAt: nil, direct: false, priority: 50, holdout: false, design: nil
        )
        note.essential = true
        offer(note)
    }

    private func offerDirect() {
        let pick: InAppMessage? = lock.withLock {
            guard onScreen == nil, !waiting else { return nil }
            let t = now()
            return list.first { $0.direct && $0.slot == nil && allowed($0, t) }
        }
        if let pick { offer(pick) }
    }

    private func offer(_ m: InAppMessage) {
        let targets: [@Sendable (InAppMessage) -> Void] = lock.withLock {
            guard !listeners.isEmpty else { return [] }
            onScreen = m.id
            showing = m
            clickedOnScreen = false
            return Array(listeners.values)
        }
        for listener in targets { deliver { listener(m) } }
    }
}
