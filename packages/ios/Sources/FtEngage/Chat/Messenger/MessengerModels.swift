import Foundation

public enum MessengerTab: String, CaseIterable, Sendable {
    case chats, calls, updates, help
    public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

public enum CallFilter: String, CaseIterable, Sendable {
    case all, missed, received, dialled
    public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// A topic the project offers before a new chat.
public struct ChatTopicChoice: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var hint: String
}

/// What the company has switched on. A part that is off is absent, never greyed out.
public struct MessengerFeatures: Sendable, Equatable {
    public struct Walkthrough: Sendable, Equatable {
        public var on = false
        public var version = 1
        public var done = false
        public var text: [String: String] = [:]
    }

    public var chats = true
    public var calls = false
    public var customerCalls = false
    public var history = false
    public var inbox = false
    public var help = false
    public var tickets = false
    public var reactions = false
    public var attachments = true
    public var voiceNotes = true
    public var screenShare = false
    public var assistant = false
    public var walkthrough = Walkthrough()
    public var order: [MessengerTab] = [.chats]
    public var first: MessengerTab?
    public var replyTime: String?
    public var topics: [ChatTopicChoice] = []
    /// One chat can be silenced on this phone.
    public var mute = false
    public var mutedChats: Set<String> = []
    /// The signed in customer can have a chat emailed to them.
    public var emailCopy = false

    public init() {}

    init(_ o: [String: Any]) {
        func flag(_ k: String, _ d: Bool = false) -> Bool { o[k] as? Bool ?? d }
        chats = flag("chats", true)
        calls = flag("calls")
        customerCalls = flag("customerCalls")
        history = flag("history")
        inbox = flag("inbox")
        help = flag("help")
        tickets = flag("tickets")
        reactions = flag("reactions")
        attachments = flag("attachments", true)
        voiceNotes = flag("voiceNotes", true)
        screenShare = flag("screenShare")
        assistant = flag("assistant")
        let w = o["walkthrough"] as? [String: Any] ?? [:]
        walkthrough = Walkthrough(on: w["on"] as? Bool ?? false, version: w["version"] as? Int ?? 1, done: w["done"] as? Bool ?? false, text: (w["text"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String })
        let tabs = o["tabs"] as? [String: Any] ?? [:]
        if let order = tabs["order"] as? [String] { self.order = order.compactMap(MessengerTab.init(rawValue:)) }
        first = (tabs["first"] as? String).flatMap(MessengerTab.init(rawValue:))
        replyTime = o["replyTime"] as? String
        topics = (o["topics"] as? [[String: Any]] ?? []).compactMap { t in
            guard let id = t["id"] as? String, let title = t["title"] as? String else { return nil }
            return ChatTopicChoice(id: id, title: title, hint: t["hint"] as? String ?? "")
        }
        mute = flag("mute")
        mutedChats = Set(o["mutedChats"] as? [String] ?? [])
        emailCopy = flag("emailCopy")
    }
}

public struct MessengerBadges: Sendable, Equatable {
    public var chats: Int?
    public var missedCalls: Int?
    public var inbox: Int?
    public var total: Int { (chats ?? 0) + (missedCalls ?? 0) + (inbox ?? 0) }
}

public struct HistoryItem: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String?
    public var state: String
    public var agentName: String?
    public var agentAvatarUrl: String?
    public var agentOnline: Bool?
    public var preview: String?
    public var unread = 0
    public var lastMessageAt = ""
    public var thisDevice = true
    public var ended: Bool { state == "ended" }

    public init(id: String, state: String, agentName: String? = nil, agentAvatarUrl: String? = nil, preview: String? = nil) {
        self.id = id
        self.state = state
        self.agentName = agentName
        self.agentAvatarUrl = agentAvatarUrl
        self.preview = preview
    }

    init(_ o: [String: Any]) {
        id = o["id"] as? String ?? ""
        title = o["title"] as? String
        state = o["state"] as? String ?? ""
        agentName = o["agentName"] as? String
        agentAvatarUrl = o["agentAvatarUrl"] as? String
        agentOnline = o["agentOnline"] as? Bool
        if let last = o["lastMessage"] as? [String: Any] { preview = last["deleted"] as? Bool == true ? "Deleted message" : last["preview"] as? String }
        unread = o["unread"] as? Int ?? 0
        lastMessageAt = o["lastMessageAt"] as? String ?? ""
        thisDevice = o["thisDevice"] as? Bool ?? true
    }
}

public struct CallItem: Sendable, Equatable, Identifiable {
    public var id: String
    public var conversationId: String
    public var chatTitle: String?
    /// `missed`, `dialled` or `received`, from the customer's side.
    public var direction: String
    public var reason: String?
    public var startedAt: String
    public var seconds: Int?
    public var agentName: String?

    init(_ o: [String: Any]) {
        id = o["id"] as? String ?? ""
        conversationId = o["conversationId"] as? String ?? ""
        chatTitle = o["chatTitle"] as? String
        direction = o["direction"] as? String ?? ""
        reason = o["reason"] as? String
        startedAt = o["startedAt"] as? String ?? ""
        seconds = o["seconds"] as? Int
        agentName = o["agentName"] as? String
    }
}

public struct TicketStep: Sendable, Equatable {
    public var at: String
    public var status: String
    public var note: String?
}

/// A ticket the team raised on one of this person's chats. The timeline comes only with a single ticket.
public struct TicketItem: Sendable, Equatable, Identifiable {
    public var id: String
    public var number: Int
    public var subject: String
    /// `open`, `pending`, `resolved` or `closed`.
    public var status: String
    public var conversationId: String?
    public var createdAt: String
    public var updatedAt: String
    public var dueAt: String?
    public var timeline: [TicketStep]
    public var done: Bool { status == "resolved" || status == "closed" }

    init(_ o: [String: Any]) {
        id = o["id"] as? String ?? ""
        number = o["number"] as? Int ?? 0
        subject = o["subject"] as? String ?? ""
        status = o["status"] as? String ?? "open"
        conversationId = o["conversationId"] as? String
        createdAt = o["createdAt"] as? String ?? ""
        updatedAt = o["updatedAt"] as? String ?? ""
        dueAt = o["dueAt"] as? String
        timeline = (o["timeline"] as? [[String: Any]] ?? []).map { TicketStep(at: $0["at"] as? String ?? "", status: $0["status"] as? String ?? "", note: $0["note"] as? String) }
    }
}

public struct ActiveCall: Sendable, Equatable {
    public var id: String
    public var conversationId: String
    public var status: String
    public var startedBy: String
    public var agentName: String?
    public var ringingUs: Bool { status == "ringing" && startedBy == "agent" }
}

public struct HelpArticle: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var topic: String
    public var summary: String
    public var steps: [String]
    /// Paragraphs shown under the summary.
    public var body: [String]
    public init(id: String, title: String, topic: String = "", summary: String = "", steps: [String] = [], body: [String] = []) {
        self.id = id
        self.title = title
        self.topic = topic
        self.summary = summary
        self.steps = steps
        self.body = body
    }
}

/// Your help content. The messenger shows a Help tab only when one is given and the company has Help on.
public protocol EngageHelpSource: Sendable {
    func search(_ query: String) async throws -> [HelpArticle]
    func helpful(_ articleId: String, _ yes: Bool) async
    /// The whole article, when a search only lists titles and summaries.
    func article(_ articleId: String) async throws -> HelpArticle?
}

public extension EngageHelpSource {
    func article(_ articleId: String) async throws -> HelpArticle? { nil }
}

/// A subject offered when starting a new chat.
public struct EngageTopic: Sendable, Identifiable {
    public var title: String
    public var subtitle: String?
    public var id: String { title }
    public init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }
}

public struct MessengerSnapshot: Sendable, Equatable {
    /// loading, ready, offline, paused or signin.
    public var status = "loading"
    public var theme: ChatTheme?
    public var features = MessengerFeatures()
    public var badges = MessengerBadges()
    public var teamOnline: Bool?
    public var call: ActiveCall?
    public var history: [HistoryItem]?
    public var historyCursor: String?
    public var query = ""
    public var calls: [CallItem]?
    public var callsCursor: String?
    public var filter = CallFilter.all
    public var inbox: [InboxMessage]?
    public var inboxSignIn = false
    /// Chats pinned on this device.
    public var pins: Set<String> = []
    /// Nil until asked for: not known is not the same as none.
    public var tickets: [TicketItem]?
    public var ticketsCursor: String?
    public var ticketsFailed = false
    /// Goes up each time the server says tickets changed, so an open ticket is read again.
    public var ticketsChanged = 0
}

public func visibleTabs(_ f: MessengerFeatures, help: Bool) -> [MessengerTab] {
    let shown = f.order.filter {
        switch $0 {
        case .chats: return f.chats
        case .calls: return f.calls && f.history
        case .updates: return f.inbox
        case .help: return f.help && help
        }
    }
    return shown.isEmpty ? [.chats] : shown
}
