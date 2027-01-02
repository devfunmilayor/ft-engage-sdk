import Combine
import Foundation

/// The customer's chat with the app's team: offline-first (history cached, messages queued and sent when back),
/// live while the screen is open, and light on data (media goes straight to storage, one socket only while visible).
/// Start it with `FtEngageChat.start(chatKey:endpoint:)` and show `EngageChatView` (FtEngageChatUI).
@MainActor
public final class FtEngageChat: ObservableObject {
    @Published public private(set) var snapshot = ChatSnapshot()

    struct Outgoing: Codable {
        var clientId: String
        var kind: String
        var body: String
        var replyTo: String?
        var at: String
        var topicId: String?
        var media: Media?
        /// The chat it was written in, or `new:…` for one not made yet. Nil in a queue kept by an older version.
        var to: String?

        struct Media: Codable {
            var bytes: Data
            var type: String
            var extra: ChatAttachment
        }
    }

    private struct Cache: Codable {
        var conversation: ChatConversation?
        var earlier: [ChatConversation]
        var theme: ChatTheme
        var messages: [ChatMessage]
    }

    private static let events = "subscription ($c: ID!, $s: Int) { chatEvents(conversationId: $c, since: $s) }"
    private static let typingOp = "mutation ($c: ID!, $t: Boolean!) { chatTyping(conversationId: $c, typing: $t) }"

    let api: ChatApi
    let store: EngageStorage
    let liveEndpoint: URL?
    private var outbox: [Outgoing] = []
    private var sendingUpload: String?
    private var flushing = false
    private var failures = 0
    private var visible = false
    private var disposed = false
    private var link: LiveLink?
    private var stopLive: (() -> Void)?
    private var lastTyping = Date.distantPast
    private var retryTask: Task<Void, Never>?
    private var readTask: Task<Void, Never>?
    private var typingTask: Task<Void, Never>?
    private var media: [String: (url: URL, until: Date)] = [:]
    private let token = TokenBox()

    private final class TokenBox: @unchecked Sendable {
        private let lock = NSLock()
        private var v = ""
        var value: String {
            get { lock.lock(); defer { lock.unlock() }; return v }
            set { lock.lock(); v = newValue; lock.unlock() }
        }
    }

    let seal: SealPolicy
    private var focus: String?
    private var pinned = false
    private var fresh = false
    /// Moves on each time the chat on screen is changed, so a slow answer for the last one is dropped.
    private var viewed = 0
    private var draft = "new:\(UUID().uuidString)"

    init(api: ChatApi, store: EngageStorage, liveEndpoint: URL?, seal: SealPolicy = SealPolicy()) {
        self.seal = seal
        self.api = api
        self.store = store
        self.liveEndpoint = liveEndpoint
    }

    /// Starts chat with its own key from the console (Support → Settings → Chat). It shows cached history at once.
    public static func start(chatKey: String, endpoint: URL, liveEndpoint: URL? = nil, storage: EngageStorage = DefaultsStorage(), installId: String? = nil, userId: String? = nil, userHash: String? = nil, userHashExpiresAt: Int? = nil, http: ChatHttp? = nil, seal: SealPolicy = SealPolicy(), deviceSecret: String? = nil) async -> FtEngageChat {
        var install = installId ?? storage.get("chat.install")
        if install == nil {
            install = "inst_" + newClientId()
            storage.set("chat.install", install)
        }
        let api = ChatApi(endpoint: endpoint, chatKey: chatKey, installId: install!, user: userId.map { ($0, userHash, userHashExpiresAt) }, http: chatHttp(endpoint, http, seal), deviceSecret: deviceSecret ?? (installId == nil ? keptDeviceSecret(storage) : storedDeviceSecret(storage)))
        api.notify = storage.get("chat.notify") != "0"
        let chat = FtEngageChat(api: api, store: storage, liveEndpoint: liveEndpoint, seal: seal)
        chat.snapshot.notify = api.notify
        chat.loadCache()
        await chat.refresh()
        return chat
    }

    /// When sealing is required a custom `http` is only used for media uploads; every API call is sealed.
    nonisolated static func chatHttp(_ endpoint: URL, _ custom: ChatHttp?, _ seal: SealPolicy) -> ChatHttp {
        if seal.isRequired { return SealedChatHttp(endpoint: endpoint, plain: custom ?? URLSessionChatHttp(), policy: seal) }
        return custom ?? SealedChatHttp(endpoint: endpoint)
    }

    static func newClientId() -> String { UUID().uuidString.lowercased() }

    private func update(_ change: (inout ChatSnapshot) -> Void) {
        var s = snapshot
        change(&s)
        if s != snapshot { snapshot = s }
        saveCache()
    }

    /// What is kept on the device belongs to whoever was signed in when it was written.
    private func forgetOthers() {
        let owner = store.get("chat.owner")
        let user = api.userId ?? ""
        if owner == user { return }
        if let owner, !owner.isEmpty {
            store.set("chat.cache", nil)
            store.set("chat.outbox", nil)
        }
        store.set("chat.owner", user)
    }

    private func loadCache() {
        forgetOthers()
        if let raw = store.get("chat.outbox"), let o = try? JSONDecoder().decode([Outgoing].self, from: Data(raw.utf8)) { outbox = o }
        var s = snapshot
        if let raw = store.get("chat.cache"), let c = try? JSONDecoder().decode(Cache.self, from: Data(raw.utf8)) {
            s.conversation = c.conversation
            s.earlier = c.earlier
            s.theme = c.theme
            // The conversation first: it says what is waiting for it.
            snapshot = s
            s.messages = mergeChatMessages(c.messages, pendingMessages())
        } else {
            s.messages = pendingMessages()
        }
        snapshot = s
    }

    private func saveCache() {
        let s = snapshot
        let c = Cache(conversation: s.conversation, earlier: s.earlier, theme: s.theme, messages: Array(s.messages.filter { $0.pending != true }.suffix(200)))
        if let d = try? JSONEncoder().encode(c) { store.set("chat.cache", String(decoding: d, as: UTF8.self)) }
    }

    private func saveOutbox() {
        let d = try? JSONEncoder().encode(outbox.filter { $0.media == nil })
        store.set("chat.outbox", d.map { String(decoding: $0, as: UTF8.self) })
    }

    /// Where a message written now belongs.
    private func target() -> String {
        if let c = snapshot.conversation, !c.ended { return c.id }
        if snapshot.conversation == nil, pinned, let focus { return focus }
        return draft
    }

    private func here(_ to: String?) -> Bool {
        guard let to else { return true }
        return to == target() || (to.hasPrefix("new:") && snapshot.conversation == nil && !pinned)
    }

    private func pendingMessages(_ shows: ((String?) -> Bool)? = nil) -> [ChatMessage] {
        outbox.filter { shows?($0.to) ?? here($0.to) }.map { o in
            var a = o.media?.extra
            a?.key = ""
            return ChatMessage(id: o.clientId, kind: o.kind, author: "customer", body: o.body, replyTo: o.replyTo, attachment: a, clientId: o.clientId, at: o.at, pending: true, failed: failures > 0)
        }
    }

    private func fail(_ e: Error) {
        if case .paused(let state) = e as? ChatError {
            update { $0.status = state == "off" ? "off" : "paused" }
        } else {
            update { $0.status = "offline" }
        }
    }

    /// Opens the session, catches up on what is new, and sends anything queued.
    public func refresh() async {
        let seen = viewed
        do {
            let s = try await api.open()
            if s.state == "paused" {
                update { $0.status = "paused"; $0.theme = s.theme ?? $0.theme }
                return
            }
            let all = s.conversations ?? []
            let known = snapshot.conversation.flatMap { $0.ended ? nil : $0 }
            let current = pinned ? (all.first { $0.id == focus } ?? snapshot.conversation) : (known ?? all.first { !$0.ended && !fresh })
            let earlier = all.filter { $0.ended && $0.id != current?.id }
            update {
                $0.status = "ready"
                $0.theme = s.theme ?? $0.theme
                $0.dataSaver = s.options?.dataSaver ?? false
                $0.blockScreenshots = s.options?.blockScreenshots ?? false
                if !earlier.isEmpty { $0.earlier = earlier }
                $0.error = nil
            }
            if let current, seen == viewed {
                let since = snapshot.conversation?.id == current.id ? snapshot.conversation!.lastSeq : 0
                let page: ChatPage
                do {
                    page = try await api.messages(current.id, since: since)
                } catch ChatError.problem(_, "history_off") {
                    page = ChatPage()
                }
                let reread = since > 0 ? await reactionsReread(current.id, held: since) : []
                let got = page.messages ?? []
                if seen == viewed { update {
                    $0.conversation = page.conversation ?? current
                    $0.messages = mergeChatMessages(since > 0 ? $0.messages : [], reread + got + pendingMessages())
                    if since == 0 { $0.hasOlder = (got.first?.seq ?? 1) > 1 }
                } }
            }
            if visible { goLive() }
            await flush()
        } catch {
            fail(error)
        }
    }

    /// Call when the chat screen appears: connects the live socket and marks messages read.
    public func show() {
        visible = true
        Task { await refresh() }
        seen()
    }

    /// Call when the chat screen goes away: the socket closes; push brings the person back.
    public func hide() {
        visible = false
        if snapshot.screen == "on" { return }
        stopLive?()
        stopLive = nil
    }

    private var wantLive: Bool { visible || snapshot.screen == "on" }

    private func goLive() {
        guard let liveEndpoint, let c = snapshot.conversation, !c.ended, stopLive == nil else { return }
        token.value = api.token
        let box = token
        link = link ?? LiveLink(url: liveEndpoint, seal: seal, payload: { ["chatToken": box.value] })
        stopLive = link?.subscribe(Self.events, ["c": c.id, "s": c.lastSeq], onEnd: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.stopLive = nil
                self.link = nil
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if self.wantLive, !self.disposed { self.goLive() }
            }
        }) { [weak self] data in
            guard let e = data["chatEvents"] as? [String: Any], let raw = try? JSONSerialization.data(withJSONObject: e) else { return }
            Task { @MainActor in self?.onEvent(e, raw) }
        }
    }

    private struct Event: Decodable {
        var conversation: ChatConversation?
        var messages: [ChatMessage]?
        var message: ChatMessage?
    }

    /// A reaction changes a message already held, which asking for newer ones never brings back.
    private func reactionsReread(_ conversationId: String, held: Int) async -> [ChatMessage] {
        guard snapshot.messages.contains(where: { $0.reactions != nil }) else { return [] }
        return (try? await api.messages(conversationId, before: held + 1))?.messages ?? []
    }

    private func replace(_ next: ChatMessage) {
        update { s in s.messages = s.messages.map { $0.id == next.id ? next : $0 } }
    }

    /// Puts the customer's reaction on a message, or takes it off with nil. Shown at once and put back if refused.
    @discardableResult
    public func react(_ messageId: String, _ emoji: String?) async -> Bool {
        guard let before = snapshot.messages.first(where: { $0.id == messageId }), before.pending != true, before.failed != true else { return false }
        var shown = before
        shown.reactions = (emoji.map { [ChatReaction(emoji: $0, by: "customer")] } ?? []) + (before.reactions ?? []).filter { $0.by != "customer" }
        replace(shown)
        let path = "/v1/chat/messages/" + (messageId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? messageId) + "/reaction"
        do {
            let body = try emoji.map { try JSONSerialization.data(withJSONObject: ["emoji": $0]) }
            let data = try await api.call(emoji == nil ? "DELETE" : "PUT", path, body)
            if let next = (try? JSONDecoder().decode(Event.self, from: data))?.message { replace(next) }
            return true
        } catch {
            replace(before)
            return false
        }
    }

    func onEvent(_ e: [String: Any], _ raw: Data) {
        let decoded = try? JSONDecoder().decode(Event.self, from: raw)
        switch e["type"] as? String {
        case "sync":
            update {
                if let c = decoded?.conversation { $0.conversation = c }
                $0.messages = mergeChatMessages($0.messages, decoded?.messages ?? [])
            }
        case "message":
            guard let m = decoded?.message else { return }
            // A change to a message older than the loaded window would show out of place.
            if snapshot.hasOlder, let oldest = snapshot.messages.first?.seq, oldest > 0, m.seq < oldest { return }
            update {
                $0.messages = mergeChatMessages($0.messages, [m])
                if m.author == "agent" || m.author == "bot" { $0.agentTyping = nil }
                if let c = $0.conversation, m.seq > c.lastSeq { $0.conversation?.lastSeq = m.seq }
            }
            if visible { seen() }
        case "cursor":
            guard var c = snapshot.conversation else { return }
            c.customerDeliveredSeq = (e["customerDeliveredSeq"] as? Int) ?? c.customerDeliveredSeq
            c.customerReadSeq = (e["customerReadSeq"] as? Int) ?? c.customerReadSeq
            c.agentReadSeq = (e["agentReadSeq"] as? Int) ?? c.agentReadSeq
            update { $0.conversation = c }
        case "typing":
            typingTask?.cancel()
            let on = e["on"] as? Bool ?? false
            update {
                let c = $0.conversation
                let who = c == nil || c?.state == "bot" ? "AI assistant" : (c?.agentName ?? "The team")
                $0.agentTyping = on ? (e["name"] as? String ?? who) : nil
            }
            if on {
                typingTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    if !Task.isCancelled { self?.update { $0.agentTyping = nil } }
                }
            }
        case "conversation":
            guard let c = decoded?.conversation else { return }
            update {
                if let before = $0.conversation, before.state != c.state { $0.agentTyping = nil }
                $0.conversation = c
            }
            if c.ended {
                update { $0.screen = nil }
                hide()
            }
        case "screen":
            onScreen(e["action"] as? String ?? "", e["data"] as? String ?? "")
        default:
            break
        }
    }

    private func uploaded(_ next: ChatUpload) {
        if sendingUpload == next.clientId, snapshot.upload != next { update { $0.upload = next } }
    }

    private func queue(_ o: Outgoing) {
        outbox.append(o)
        saveOutbox()
        update { $0.messages = mergeChatMessages($0.messages, pendingMessages()) }
        Task { await flush() }
    }

    /// Sends text. Works offline: it shows at once with a clock and goes when the network is back.
    /// A `topicId` from the project's topics places the chat the message opens.
    public func send(_ text: String, replyTo: String? = nil, topicId: String? = nil) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, snapshot.conversation?.ended != true else { return }
        queue(Outgoing(clientId: Self.newClientId(), kind: "text", body: body, replyTo: replyTo, at: ChatMessage.iso.string(from: Date()), topicId: topicId, to: target()))
    }

    /// Sends a picture, voice note or PDF that the screen already compressed.
    public func sendMedia(_ kind: String, bytes: Data, type: String, extra: ChatAttachment, caption: String = "", replyTo: String? = nil) {
        guard snapshot.conversation?.ended != true else { return }
        queue(Outgoing(clientId: Self.newClientId(), kind: kind, body: caption.trimmingCharacters(in: .whitespacesAndNewlines), replyTo: replyTo, at: ChatMessage.iso.string(from: Date()), media: .init(bytes: bytes, type: type, extra: extra), to: target()))
    }

    private func onScreen(_ action: String, _ data: String) {
        switch action {
        case "ask":
            update {
                $0.screen = "asked"
                $0.screenAskedBy = data.isEmpty ? nil : data
            }
        case "on":
            update { $0.screen = "on" }
        case "declined", "stopped", "withdrawn":
            update {
                $0.screen = nil
                $0.point = nil
                $0.highlight = nil
            }
            if !visible { hide() }
        case "highlight":
            let v = data.split(separator: ",").compactMap { Double($0) }
            if v.count == 4 { update { $0.highlight = ChatHighlight(x: v[0], y: v[1], w: v[2], h: v[3]) } }
        case "clear":
            update { $0.highlight = nil; $0.point = nil }
        case "agent_on":
            Task { await viewingAgentScreen() }
        case "agent_frame":
            if data.hasPrefix("data:image/") { update { $0.agentFrame = data; $0.agentSharing = true } }
        case "agent_off":
            update { $0.agentFrame = nil; $0.agentSharing = false }
        case "point":
            let xy = data.split(separator: ",").compactMap { Double($0) }
            if xy.count == 2 { update { $0.point = ChatPoint(x: xy[0], y: xy[1], at: Date()) } }
        default:
            break
        }
    }

    /// Answers the team's ask to see this app's screen. Only the app is shared, masked like replay, never the phone.
    public func answerScreenShare(accept: Bool) async { await answerScreenShare(accept: accept, tools: []) }

    /// As above, also saying what the team may draw on this screen (`point`, `highlight`).
    public func answerScreenShare(accept: Bool, tools: [String]) async {
        guard let c = snapshot.conversation, snapshot.screen == "asked" else { return }
        update { $0.screen = accept ? "on" : nil }
        do {
            var body: [String: Any] = ["conversationId": c.id, "action": accept ? "accept" : "decline"]
            if accept, !tools.isEmpty { body["tools"] = tools }
            _ = try await api.post("/v1/chat/screen", body)
            if accept { goLive() }
        } catch {
            update { $0.screen = nil }
        }
    }

    /// Stops sharing the screen; the team sees how long it lasted.
    public func stopScreenShare() async {
        guard let c = snapshot.conversation, snapshot.screen != nil else { return }
        update {
            $0.screen = nil
            $0.point = nil
            $0.highlight = nil
        }
        if !visible { hide() }
        _ = try? await api.post("/v1/chat/screen", ["conversationId": c.id, "action": "stop"])
    }

    /// Sends one masked frame while sharing (`data:image/jpeg;base64,…`). Never throws; false when it was not taken.
    @discardableResult
    public func sendScreenFrame(_ dataUrl: String) async -> Bool {
        guard let c = snapshot.conversation, snapshot.screen == "on" else { return false }
        do {
            _ = try await api.post("/v1/chat/screen/frame", ["conversationId": c.id, "frame": dataUrl])
            return true
        } catch ChatError.problem(409, _) {
            update { $0.screen = nil }
            return false
        } catch {
            return false
        }
    }

    /// The server will never take this message (too long, chat ended, bad reply): drop it rather than retry forever.
    static func permanent(_ status: Int) -> Bool { (400..<500).contains(status) && ![401, 402, 408, 429].contains(status) }

    /// A reply to a message that was still sending points at its stored copy; anything else not stored is dropped.
    private func storedId(_ id: String?) -> String? {
        guard let id else { return nil }
        return snapshot.messages.first { $0.pending != true && ($0.id == id || $0.clientId == id) }?.id
    }

    private func flush() async {
        guard !flushing, snapshot.status != "paused", snapshot.status != "off" else { return }
        flushing = true
        defer { flushing = false }
        do {
            while let o = outbox.first {
                let shown = snapshot.conversation
                var conversationId: String?
                if let to = o.to {
                    conversationId = to.hasPrefix("new:") || (to == shown?.id && shown?.ended == true) ? nil : to
                } else {
                    conversationId = shown.flatMap { $0.ended ? nil : $0.id }
                }
                var body: [String: Any] = ["clientId": o.clientId, "kind": o.kind, "body": o.body]
                if let r = storedId(o.replyTo) { body["replyTo"] = r }
                if let m = o.media {
                    let up: (conversationId: String, key: String)
                    do {
                        defer { sendingUpload = nil; if snapshot.upload != nil { update { $0.upload = nil } } }
                        sendingUpload = o.clientId
                        up = try await api.upload(conversationId, kind: o.kind, type: m.type, bytes: m.bytes) { [weak self] sent in
                            // Steps of five, so a large file does not redraw the chat for every packet.
                            let next = ChatUpload(clientId: o.clientId, percent: sent * 100 / max(1, m.bytes.count) / 5 * 5)
                            Task { @MainActor in self?.uploaded(next) }
                        }
                    }
                    conversationId = up.conversationId
                    var a = m.extra
                    a.key = up.key
                    a.size = m.bytes.count
                    body["attachment"] = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(a))
                }
                if let c = conversationId { body["conversationId"] = c } else if let t = o.topicId { body["topicId"] = t }
                let data: Data
                do {
                    data = try await api.post("/v1/chat/messages", body)
                } catch ChatError.problem(_, "chat_ended") where conversationId != nil {
                    // The team ended that chat while this waited: it starts the next one.
                    outbox[0].to = "new:\(o.clientId)"
                    saveOutbox()
                    continue
                } catch ChatError.problem(let status, let code) where Self.permanent(status) {
                    outbox.removeFirst()
                    saveOutbox()
                    update {
                        $0.error = code
                        $0.messages.removeAll { $0.clientId == o.clientId && $0.pending == true }
                    }
                    if status == 409 { Task { await refresh() } }
                    continue
                }
                let page = try JSONDecoder().decode(ChatPage.self, from: data)
                let onScreen = here(o.to)
                outbox.removeFirst()
                // What was queued behind it for the same new chat follows it there.
                if let made = page.conversation?.id, let to = o.to, to.hasPrefix("new:") {
                    for i in outbox.indices where outbox[i].to == to { outbox[i].to = made }
                    if draft == to { draft = "new:\(Self.newClientId())" }
                }
                saveOutbox()
                if !onScreen { continue }
                let fresh = snapshot.conversation?.id != page.conversation?.id
                let waiting = pendingMessages { $0 == nil || $0 == page.conversation?.id }
                update {
                    $0.conversation = page.conversation ?? $0.conversation
                    $0.messages = mergeChatMessages(fresh ? waiting : $0.messages, page.messages ?? [])
                    if let conduct = page.conduct { $0.conduct = conduct }
                    if $0.status == "offline" { $0.status = "ready" }
                }
                if fresh, visible { goLive() }
            }
            failures = 0
        } catch {
            if case .paused = error as? ChatError { fail(error); return }
            failures += 1
            update {
                $0.status = "offline"
                $0.messages = mergeChatMessages($0.messages, pendingMessages())
            }
            retryTask?.cancel()
            let wait = min(60.0, pow(2.0, Double(failures)))
            retryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self, !Task.isCancelled, !self.disposed else { return }
                await self.refresh()
            }
        }
    }

    /// The customer's "Chat notifications" switch, kept on this device. Off: replies do not push to this phone.
    public func setNotifications(_ on: Bool) async {
        store.set("chat.notify", on ? "1" : "0")
        api.notify = on
        update { $0.notify = on }
        _ = try? await api.open(force: true)
    }

    /// Call as the person types; the team sees "typing", at most one signal every 3 seconds.
    public func typing() {
        guard let c = snapshot.conversation, !c.ended, let link, Date().timeIntervalSince(lastTyping) >= 3 else { return }
        lastTyping = Date()
        link.send(Self.typingOp, ["c": c.id, "t": true])
    }

    /// Clears the foul language notice after the customer has seen it.
    public func dismissConduct() {
        if snapshot.conduct != nil { update { $0.conduct = nil } }
    }

    /// Marks everything shown as read (the screen is open and scrolled to the newest message).
    public func seen() {
        guard let c = snapshot.conversation else { return }
        let last = snapshot.messages.filter { $0.pending != true && !$0.mine }.map(\.seq).max() ?? 0
        guard last > c.customerReadSeq else { return }
        readTask?.cancel()
        readTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self, !Task.isCancelled else { return }
            _ = try? await self.api.post("/v1/chat/read", ["conversationId": c.id, "seq": last])
        }
    }

    private func act(_ path: String, _ extra: [String: Any] = [:]) async {
        guard let c = snapshot.conversation else { return }
        do {
            let page = try JSONDecoder().decode(ChatPage.self, from: try await api.post(path, extra.merging(["conversationId": c.id]) { a, _ in a }))
            if let conv = page.conversation { update { $0.conversation = conv } }
        } catch {
            update { $0.error = "\(error)" }
        }
    }

    public func talkToPerson() async { await act("/v1/chat/handoff") }
    public func end() async { await act("/v1/chat/end") }
    public func rate(_ rating: Int, comment: String? = nil) async {
        var b: [String: Any] = ["rating": rating]
        if let comment, !comment.isEmpty { b["comment"] = comment }
        await act("/v1/chat/rating", b)
    }

    /// Tells the team about a screenshot or screen recording (`screenshot`, `recording_started`, `recording_stopped`).
    public func captured(_ event: String) async { await act("/v1/chat/capture", ["event": event]) }

    /// Leaves an ended chat behind; the next message starts a new one.
    public func startNewChat() {
        guard let c = snapshot.conversation, c.ended else { return }
        viewed += 1
        draft = "new:\(Self.newClientId())"
        update {
            $0.earlier = [c] + $0.earlier.filter { $0.id != c.id }
            $0.conversation = nil
            $0.messages = []
        }
    }

    public func remove(_ messageId: String) async {
        let id = messageId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? messageId
        do { _ = try await api.call("DELETE", "/v1/chat/messages/" + id) } catch { update { $0.error = "\(error)" } }
    }

    public func loadOlder() async {
        guard let c = snapshot.conversation, snapshot.hasOlder, let first = snapshot.messages.first(where: { $0.pending != true }) else { return }
        guard let page = try? await api.messages(c.id, before: first.seq) else { return }
        update {
            $0.messages = mergeChatMessages(page.messages ?? [], $0.messages)
            $0.hasOlder = page.more ?? false
        }
    }

    /// A 15-minute link to a picture or voice note, cached while it is valid.
    public func mediaUrl(_ key: String) async -> URL? {
        guard !key.isEmpty else { return nil }
        if let hit = media[key], hit.until > Date() { return hit.url }
        guard let url = try? await api.mediaUrl(key) else { return nil }
        media[key] = (url, Date().addingTimeInterval(12 * 60))
        return url
    }

    func reopen() async {
        guard (try? await api.open(force: true)) != nil else { return }
        await refresh()
    }

    private func switchTo(_ next: ChatConversation?) {
        viewed += 1
        stopLive?()
        stopLive = nil
        update {
            $0.conversation = next
            $0.messages = next == nil ? pendingMessages() : []
            $0.hasOlder = false
            $0.agentTyping = nil
        }
    }

    /// Shows one past or open chat (the messenger's list was tapped).
    public func view(_ conversationId: String) async {
        focus = conversationId
        pinned = true
        fresh = false
        if snapshot.conversation?.id == conversationId { return await refresh() }
        switchTo(nil)
        do {
            let page = try await api.messages(conversationId)
            guard let conv = page.conversation, focus == conversationId else { return }
            switchTo(conv)
            let msgs = page.messages ?? []
            update {
                $0.status = "ready"
                $0.messages = mergeChatMessages(msgs, pendingMessages())
                $0.hasOlder = (msgs.first?.seq ?? 1) > 1
            }
            if visible {
                seen()
                goLive()
            }
        } catch {
            fail(error)
        }
    }

    /// A blank thread: the next message starts a new chat.
    public func openNewConversation() {
        focus = nil
        pinned = false
        fresh = true
        draft = "new:\(Self.newClientId())"
        switchTo(nil)
    }

    public func leaveView() {
        pinned = false
        fresh = false
    }

    /// The customer offers to show this app's screen; `tools` is what the team may draw on it.
    public func shareScreen(tools: [String] = []) async {
        guard let c = snapshot.conversation, !c.ended, snapshot.screen != "on" else { return }
        if snapshot.screen != "asked" {
            do {
                _ = try await api.post("/v1/chat/screen", ["conversationId": c.id, "action": "offer"])
            } catch {
                update { $0.error = "screen_offer_failed" }
                return
            }
            update { $0.screen = "asked" }
        }
        await answerScreenShare(accept: true, tools: tools)
    }

    private func viewingAgentScreen() async {
        guard let c = snapshot.conversation else { return }
        update { $0.agentSharing = true }
        _ = try? await api.post("/v1/chat/screen", ["conversationId": c.id, "action": "viewing"])
    }

    /// Stops timers and the socket; call when the app no longer needs chat (tests, sign-out).
    public func dispose() {
        hide()
        retryTask?.cancel()
        readTask?.cancel()
        typingTask?.cancel()
        disposed = true
    }
}
