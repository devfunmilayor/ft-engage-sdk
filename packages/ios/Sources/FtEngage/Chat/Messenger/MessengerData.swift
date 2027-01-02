import Combine
import Foundation

/// What the messenger shows besides the open thread: features, badges, past chats, calls and updates. Nothing is polled:
/// `chatOverview` says which part changed and only that part is read again.
@MainActor
public final class MessengerData: ObservableObject {
    @Published public private(set) var snapshot = MessengerSnapshot()
    public let chat: FtEngageChat
    let link: LiveLink?
    private let jitter: () -> Double
    private let presence: Double
    private var dirty: Set<String> = []
    private var later: Task<Void, Never>?
    private var teamStale: Task<Void, Never>?
    private var agentsStale: Task<Void, Never>?
    private var again: Task<Void, Never>?
    private var stopOverview: (() -> Void)?
    private var drops = 0
    private var disposed = false
    /// The server refused the lists of this customer, whatever else it answers.
    private var listRefused = false
    private var searches = 0
    private let token = Token()

    private final class Token: @unchecked Sendable {
        private let lock = NSLock()
        private var v = ""
        var value: String {
            get { lock.withLock { v } }
            set { lock.withLock { v = newValue } }
        }
    }

    public init(chat: FtEngageChat, jitter: @escaping () -> Double = { Double.random(in: 0..<3) }, presence: Double = 90) {
        self.chat = chat
        self.jitter = jitter
        self.presence = presence
        chat.api.messenger = true
        let box = token
        link = chat.liveEndpoint.map { LiveLink(url: $0, seal: chat.seal, payload: { ["chatToken": box.value] }) }
    }

    /// True when voice calls can be signalled.
    public var live: Bool { link != nil }

    private func set(_ change: (inout MessengerSnapshot) -> Void) {
        guard !disposed else { return }
        var s = snapshot
        change(&s)
        if listRefused, s.status == "ready" { s.status = "signin" }
        if s != snapshot { snapshot = s }
    }

    public func start() async {
        loadPins()
        await chat.refresh()
        await loadState()
        await pushTour()
        listen()
    }

    private func listen() {
        stopOverview?()
        stopOverview = nil
        guard let link, !disposed, !chat.api.token.isEmpty else { return }
        token.value = chat.api.token
        stopOverview = link.subscribe("subscription { chatOverview }", [:], onEnd: { [weak self] in
            Task { @MainActor in self?.retry() }
        }) { [weak self] data in
            guard let changed = (data["chatOverview"] as? [String: Any])?["changed"] as? [String] else { return }
            Task { @MainActor in
                self?.drops = 0
                self?.overview(changed)
            }
        }
    }

    private func retry() {
        guard !disposed else { return }
        again?.cancel()
        let wait = min(60, 3 * pow(2, Double(min(drops, 5))))
        drops += 1
        again = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            if !Task.isCancelled { self?.listen() }
        }
    }

    /// A push said these parts changed. Company-wide ones wait a little so every open app does not read at once.
    public func overview(_ changed: [String]) {
        dirty.formUnion(changed)
        later?.cancel()
        let wait = changed.allSatisfy { $0 == "settings" || $0 == "presence" } ? jitter() : 0
        later = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
            if !Task.isCancelled { await self?.apply() }
        }
    }

    /// Waits for reads started by a push.
    func settled() async { await later?.value }

    private func apply() async {
        guard !dirty.isEmpty, !disposed else { return }
        var areas = dirty
        dirty = []
        if areas.contains("settings"), chat.api.paused || snapshot.status == "paused" {
            await chat.reopen()
            listen()
            areas.formUnion(["chats", "calls", "inbox", "tour"])
        }
        await loadState()
        let f = snapshot.features
        if areas.contains("chats") {
            if f.history { await loadHistory() }
            await chat.refresh()
        }
        if areas.contains("calls"), f.calls, f.history { await loadCalls() }
        if areas.contains("inbox"), f.inbox { await loadInbox() }
        if areas.contains("tickets"), f.tickets {
            set { $0.ticketsChanged += 1 }
            if snapshot.tickets != nil { await loadTickets() }
        }
        if areas.contains("tour") { await pushTour() }
    }

    private func signInNeeded(_ e: Error) -> Bool {
        if case .problem(_, let code) = e as? ChatError { return code == "identity_required" || code == "device_proof_required" }
        return false
    }

    private func object(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        let data = try await chat.api.call(method, path, try body.map { try JSONSerialization.data(withJSONObject: $0) })
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func guarded(_ work: () async throws -> Void) async {
        do {
            try await work()
            set { if $0.status == "offline" || $0.status == "loading" || $0.status == "signin" { $0.status = "ready" } }
        } catch {
            if signInNeeded(error) {
                listRefused = true
                return set { $0.status = "signin" }
            }
            switch error as? ChatError {
            case .paused: set { $0.status = "paused" }
            case .problem(_, let code) where code.hasSuffix("_off"): await loadState()
            case .problem(404, _), .problem(501, _): set { $0.status = "ready" }
            default: set { $0.status = "offline" }
            }
        }
    }

    public func loadState() async {
        do {
            apply(state: try await object("GET", "/v1/chat/state"))
        } catch {
            if signInNeeded(error) { return set { $0.status = "signin" } }
            switch error as? ChatError {
            case .paused: set { $0.status = "paused" }
            case .problem(let status, _) where !chat.api.token.isEmpty:
                if let raw = (try? JSONSerialization.jsonObject(with: chat.api.raw)) as? [String: Any], raw["features"] != nil { apply(state: raw) }
                set { $0.status = status >= 500 ? "offline" : "ready" }
            default: set { $0.status = "offline" }
            }
        }
    }

    private func apply(state j: [String: Any]) {
        let theme = (j["theme"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { try? JSONDecoder().decode(ChatTheme.self, from: $0) }
        set {
            $0.status = j["state"] as? String == "paused" ? "paused" : "ready"
            if let theme { $0.theme = theme }
            if let f = j["features"] as? [String: Any] { $0.features = MessengerFeatures(f) }
            if let b = j["badges"] as? [String: Any] { $0.badges = MessengerBadges(chats: b["chats"] as? Int, missedCalls: b["missedCalls"] as? Int, inbox: b["inbox"] as? Int) }
            if let c = j["call"] {
                $0.call = (c as? [String: Any]).map {
                    ActiveCall(id: $0["id"] as? String ?? "", conversationId: $0["conversationId"] as? String ?? "", status: $0["status"] as? String ?? "", startedBy: $0["startedBy"] as? String ?? "", agentName: $0["agentName"] as? String)
                }
            }
            $0.teamOnline = (j["team"] as? [String: Any])?["online"] as? Bool
        }
        teamStale?.cancel()
        if snapshot.teamOnline != nil {
            teamStale = after(presence) { $0.teamOnline = nil }
        }
    }

    private func after(_ seconds: Double, _ change: @escaping (inout MessengerSnapshot) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            if !Task.isCancelled { self?.set(change) }
        }
    }

    private func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }

    private func rows(_ j: [String: Any], _ key: String) -> [[String: Any]] { j[key] as? [[String: Any]] ?? [] }

    public func loadHistory(_ query: String? = nil, more: Bool = false) async {
        let query = query ?? snapshot.query
        await guarded {
            var q: [String] = []
            if !query.isEmpty { q.append("q=\(enc(query))") }
            if more, let c = snapshot.historyCursor { q.append("cursor=\(enc(c))") }
            searches += 1
            let asked = searches
            let j = try await object("GET", "/v1/chat/history" + (q.isEmpty ? "" : "?" + q.joined(separator: "&")))
            guard asked == searches else { return }
            let chats = rows(j, "chats").map(HistoryItem.init)
            listRefused = false
            set {
                $0.query = query
                $0.history = more ? ($0.history ?? []) + chats : chats
                $0.historyCursor = j["nextCursor"] as? String
            }
            agentsStale?.cancel()
            agentsStale = after(presence) { s in s.history = s.history?.map { var h = $0; h.agentOnline = nil; return h } }
        }
    }

    public func loadCalls(_ filter: CallFilter? = nil, more: Bool = false) async {
        let filter = filter ?? snapshot.filter
        await guarded {
            if filter != snapshot.filter { set { $0.filter = filter; $0.calls = [] } }
            let cursor = more ? snapshot.callsCursor.map { "&cursor=\(enc($0))" } ?? "" : ""
            let j = try await object("GET", "/v1/chat/calls?filter=\(filter.rawValue)\(cursor)")
            guard snapshot.filter == filter else { return }
            let calls = rows(j, "calls").map(CallItem.init)
            listRefused = false
            set {
                $0.calls = more ? ($0.calls ?? []) + calls : calls
                $0.callsCursor = j["nextCursor"] as? String
            }
        }
    }

    public func seeCalls() async {
        await guarded {
            guard (snapshot.badges.missedCalls ?? 0) > 0 else { return }
            _ = try await object("POST", "/v1/chat/calls/seen", [:])
            set { $0.badges.missedCalls = 0 }
        }
    }

    public func loadTickets(more: Bool = false) async {
        set { $0.ticketsFailed = false }
        do {
            let cursor = more ? snapshot.ticketsCursor.map { "?cursor=\(enc($0))" } ?? "" : ""
            let j = try await object("GET", "/v1/chat/tickets" + cursor)
            let tickets = rows(j, "tickets").map(TicketItem.init)
            set {
                $0.tickets = more ? ($0.tickets ?? []) + tickets : tickets
                $0.ticketsCursor = j["nextCursor"] as? String
            }
        } catch ChatError.problem(_, "tickets_off") {
            await loadState()
        } catch {
            set { $0.ticketsFailed = true }
        }
    }

    /// One ticket with its timeline, or nil when it cannot be read now.
    public func ticket(_ id: String) async -> TicketItem? {
        (try? await object("GET", "/v1/chat/tickets/" + enc(id))).map(TicketItem.init)
    }

    public func loadInbox() async {
        await guarded {
            do {
                let data = try await chat.api.call("GET", "/v1/chat/inbox")
                set { $0.inbox = Inbox.parse(data)?.messages ?? []; $0.inboxSignIn = false }
            } catch let e where signInNeeded(e) && !chat.api.token.isEmpty {
                set { $0.inbox = []; $0.inboxSignIn = true }
            }
        }
    }

    public func readInbox(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        set { s in
            s.inbox = s.inbox?.map { var m = $0; if ids.contains(m.id) { m.read = true }; return m }
            if s.badges.inbox != nil { s.badges.inbox = s.inbox?.filter { !$0.read }.count ?? 0 }
        }
        await guarded {
            for i in stride(from: 0, to: ids.count, by: 100) {
                _ = try await object("POST", "/v1/chat/inbox/read", ["ids": Array(ids[i..<min(i + 100, ids.count)])])
            }
        }
    }

    private var pinsKey: String { "messenger.pins.\(chat.api.userId ?? "")" }

    private func loadPins() {
        guard let raw = chat.store.get(pinsKey), let pins = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)) else { return }
        set { $0.pins = Set(pins) }
    }

    /// Silences one chat on this device. Shown at once and put back if refused.
    @discardableResult
    public func setChatMuted(_ conversationId: String, _ muted: Bool) async -> Bool {
        func show(_ on: Bool) {
            set {
                if on { $0.features.mutedChats.insert(conversationId) } else { $0.features.mutedChats.remove(conversationId) }
            }
        }
        show(muted)
        do {
            _ = try await object("PUT", "/v1/chat/conversations/\(Self.segment(conversationId))/mute", ["muted": muted])
            return true
        } catch {
            show(!muted)
            return false
        }
    }

    /// Asks for a copy by email. Returns the line to show the customer.
    public func emailChat(_ conversationId: String) async -> String {
        do {
            _ = try await object("POST", "/v1/chat/conversations/\(Self.segment(conversationId))/email", [:])
            return "Sent. Check your email."
        } catch ChatError.problem(_, let code) {
            if code == "no_email" { return "There is no email address on your account." }
            if code == "rate_limited" { return "A copy was sent a little while ago. Try again later." }
            return "The copy could not be sent."
        } catch {
            return "The copy could not be sent. Check your network."
        }
    }

    /// The Help tab fed by the articles the team published, for an app with no source of its own.
    public var servedHelp: EngageHelpSource { ServedHelp(data: self) }

    static func segment(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? ""
    }

    func help(query: String) async throws -> [HelpArticle] {
        var path = "/v1/chat/help"
        if !query.isEmpty { path += "?q=\(Self.segment(query))" }
        let found = try await object("GET", path)
        return (found[query.isEmpty ? "mostRead" : "articles"] as? [[String: Any]] ?? []).map(Self.article)
    }

    func helpArticle(_ id: String) async throws -> HelpArticle {
        Self.article(try await object("GET", "/v1/chat/help/\(Self.segment(id))"))
    }

    func helpFeedback(_ id: String, _ helpful: Bool) async {
        _ = try? await object("POST", "/v1/chat/help/\(Self.segment(id))/feedback", ["helpful": helpful])
    }

    private static func article(_ a: [String: Any]) -> HelpArticle {
        HelpArticle(id: a["id"] as? String ?? "", title: a["title"] as? String ?? "", topic: a["topic"] as? String ?? "", summary: a["summary"] as? String ?? "",
                    steps: a["steps"] as? [String] ?? [], body: a["body"] as? [String] ?? [])
    }

    /// Keeps a chat at the top of the list on this device.
    public func togglePin(_ conversationId: String) {
        set { if $0.pins.remove(conversationId) == nil { $0.pins.insert(conversationId) } }
        chat.store.set(pinsKey, (try? JSONEncoder().encode(snapshot.pins.sorted())).map { String(decoding: $0, as: UTF8.self) })
    }

    private var tourKey: String { "messenger.tour.\(chat.api.userId ?? "")" }

    private var tour: [String: Any]? {
        chat.store.get(tourKey).flatMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
    }

    private func keep(_ t: [String: Any]) {
        chat.store.set(tourKey, (try? JSONSerialization.data(withJSONObject: t)).map { String(decoding: $0, as: UTF8.self) })
    }

    /// `completed` or `skipped`; saved on the device first, so it works offline.
    public func saveTour(_ status: String, step: Int) async {
        keep(["version": snapshot.features.walkthrough.version, "status": status, "step": step, "synced": false])
        await pushTour()
    }

    private func pushTour() async {
        guard var t = tour, t["synced"] as? Bool != true else { return }
        do {
            _ = try await object("PUT", "/v1/chat/tour", ["version": t["version"] ?? 1, "status": t["status"] ?? "skipped", "step": t["step"] ?? 0])
            t["synced"] = true
            keep(t)
        } catch {
            return
        }
    }

    public var tourDue: Bool {
        let w = snapshot.features.walkthrough
        guard w.on, !w.done else { return false }
        return (tour?["version"] as? Int ?? 0) < w.version
    }

    /// Reads everything again, for the "Try again" button.
    public func reload() async {
        await chat.refresh()
        await loadState()
        if snapshot.features.history { await loadHistory() }
    }

    public func dispose() {
        disposed = true
        for t in [later, teamStale, agentsStale, again] { t?.cancel() }
        stopOverview?()
    }
}

@MainActor
private final class ServedHelp: EngageHelpSource {
    private let data: MessengerData
    init(data: MessengerData) { self.data = data }
    func search(_ query: String) async throws -> [HelpArticle] { try await data.help(query: query) }
    func helpful(_ articleId: String, _ yes: Bool) async { await data.helpFeedback(articleId, yes) }
    func article(_ articleId: String) async throws -> HelpArticle? { try await data.helpArticle(articleId) }
}
