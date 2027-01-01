import Foundation

/// A picture, voice note or PDF in a chat. `key` is empty while it is still uploading.
public struct ChatAttachment: Codable, Sendable, Equatable {
    public var key: String
    public var mime: String
    public var size: Int?
    public var w: Int?
    public var h: Int?
    public var durationMs: Int?
    public var waveform: [Int]?
    public var thumb: String?
    public var name: String?

    public init(key: String = "", mime: String, size: Int? = nil, w: Int? = nil, h: Int? = nil, durationMs: Int? = nil, waveform: [Int]? = nil, thumb: String? = nil, name: String? = nil) {
        self.key = key; self.mime = mime; self.size = size; self.w = w; self.h = h
        self.durationMs = durationMs; self.waveform = waveform; self.thumb = thumb; self.name = name
    }
}

/// What a system line is about, so each side words it for itself.
public struct ChatMeta: Codable, Sendable, Equatable {
    public var event: String
    public var by: String?
    public var name: String?
    /// The rep's photo, on "joined" lines.
    public var avatarUrl: String?
    public var rating: Int?
    /// How long a finished call lasted, and whether it was missed.
    public var seconds: Int?
    public var callId: String?
    public var callStatus: String?
    /// Why a call ended: `completed`, `no_answer`, `declined` or `cancelled`.
    public var callReason: String?

    /// What the call card says, from the customer's side.
    public var callTitle: String {
        if callStatus != "missed" { return "Voice call" }
        if callReason == "declined" { return "Call declined" }
        if by != "customer" { return "Missed call" }
        return callReason == "cancelled" ? "Call cancelled" : "Call not answered"
    }

    /// Only a call the customer did not get to is marked in the warning colour.
    public var callAlert: Bool { callStatus == "missed" && by != "customer" && callReason != "declined" }
}

/// The reactions a message can take. The server refuses any other.
public let chatReactions = ["👍", "❤️", "😂", "😮", "😢", "🙏"]

/// One side's reaction to a message: `customer` or `agent`.
public struct ChatReaction: Codable, Sendable, Equatable {
    public var emoji: String
    public var by: String
    public init(emoji: String, by: String) { self.emoji = emoji; self.by = by }
}

public struct ChatMessage: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var seq: Int
    public var kind: String
    public var author: String
    public var authorName: String?
    /// The rep's photo, when they have one.
    public var authorAvatarUrl: String?
    public var body: String
    public var replyTo: String?
    public var attachment: ChatAttachment?
    public var masked: Bool?
    public var deleted: Bool?
    public var meta: ChatMeta?
    public var clientId: String?
    public var at: String
    /// Not on the server yet: queued while offline, or uploading.
    public var pending: Bool?
    public var failed: Bool?
    /// Nil while the company has reactions off.
    public var reactions: [ChatReaction]? = nil

    public init(id: String, seq: Int = 0, kind: String, author: String, authorName: String? = nil, body: String, replyTo: String? = nil, attachment: ChatAttachment? = nil, masked: Bool? = nil, deleted: Bool? = nil, meta: ChatMeta? = nil, clientId: String? = nil, at: String, pending: Bool? = nil, failed: Bool? = nil) {
        self.id = id; self.seq = seq; self.kind = kind; self.author = author; self.authorName = authorName; self.body = body
        self.replyTo = replyTo; self.attachment = attachment; self.masked = masked; self.deleted = deleted; self.meta = meta
        self.clientId = clientId; self.at = at; self.pending = pending; self.failed = failed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 0
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "text"
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? "agent"
        authorName = try c.decodeIfPresent(String.self, forKey: .authorName)
        authorAvatarUrl = try c.decodeIfPresent(String.self, forKey: .authorAvatarUrl)
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        replyTo = try c.decodeIfPresent(String.self, forKey: .replyTo)
        attachment = try c.decodeIfPresent(ChatAttachment.self, forKey: .attachment)
        masked = try c.decodeIfPresent(Bool.self, forKey: .masked)
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted)
        meta = try c.decodeIfPresent(ChatMeta.self, forKey: .meta)
        clientId = try c.decodeIfPresent(String.self, forKey: .clientId)
        at = try c.decodeIfPresent(String.self, forKey: .at) ?? ChatMessage.iso.string(from: Date())
        pending = try c.decodeIfPresent(Bool.self, forKey: .pending)
        failed = try c.decodeIfPresent(Bool.self, forKey: .failed)
        reactions = try? c.decodeIfPresent([ChatReaction].self, forKey: .reactions)
    }

    public var mine: Bool { author == "customer" }
    public var myReaction: String? { reactions?.first { $0.by == "customer" }?.emoji }
    public var isSystem: Bool { kind == "system" || kind == "rating" }
    public var date: Date { ChatMessage.iso.date(from: at) ?? ChatMessage.isoShort.date(from: at) ?? Date() }

    nonisolated(unsafe) static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    nonisolated(unsafe) static let isoShort = ISO8601DateFormatter()
}

public struct ChatCall: Codable, Sendable, Equatable {
    public var id: String
    public var status: String
    public var startedBy: String
}

public struct ChatConversation: Codable, Sendable, Equatable {
    public var id: String
    /// bot, queued, agent or ended. An ended chat is locked.
    public var state: String
    public var agentName: String?
    /// The rep's photo, when they have one.
    public var agentAvatarUrl: String?
    public var lastSeq: Int
    public var customerReadSeq: Int
    public var agentReadSeq: Int
    public var customerDeliveredSeq: Int
    public var endedBy: String?
    public var rating: Int?
    public var call: ChatCall?

    public var ended: Bool { state == "ended" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "bot"
        agentName = try c.decodeIfPresent(String.self, forKey: .agentName)
        agentAvatarUrl = try c.decodeIfPresent(String.self, forKey: .agentAvatarUrl)
        lastSeq = try c.decodeIfPresent(Int.self, forKey: .lastSeq) ?? 0
        customerReadSeq = try c.decodeIfPresent(Int.self, forKey: .customerReadSeq) ?? 0
        agentReadSeq = try c.decodeIfPresent(Int.self, forKey: .agentReadSeq) ?? 0
        customerDeliveredSeq = try c.decodeIfPresent(Int.self, forKey: .customerDeliveredSeq) ?? 0
        endedBy = try c.decodeIfPresent(String.self, forKey: .endedBy)
        rating = try c.decodeIfPresent(Int.self, forKey: .rating)
        call = try c.decodeIfPresent(ChatCall.self, forKey: .call)
    }
}

/// Every colour a chat screen draws in one mode, from the server, already checked for readable contrast.
public struct ChatColorSet: Codable, Sendable, Equatable {
    public var background, header, onHeader, accent, onAccent, mine, onMine, theirs, onTheirs, muted, tick, link: String

    /// True when every colour is a well-formed #RRGGBB, so a screen can trust it.
    public var valid: Bool {
        [background, header, onHeader, accent, onAccent, mine, onMine, theirs, onTheirs, muted, tick, link]
            .allSatisfy { $0.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil }
    }
}

public struct ChatThemeColors: Codable, Sendable, Equatable {
    public var light: ChatColorSet
    public var dark: ChatColorSet
}

public struct ChatTheme: Codable, Sendable, Equatable {
    public var accent: String?
    public var teamName: String?
    public var avatarUrl: String?
    public var greeting: String
    /// The preset palette chosen in the console, or nil for one made from the accent.
    public var palette: String?
    /// The server's colours for light and dark mode; nil from older servers.
    public var colors: ChatThemeColors?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accent = try c.decodeIfPresent(String.self, forKey: .accent)
        teamName = try c.decodeIfPresent(String.self, forKey: .teamName)
        avatarUrl = try c.decodeIfPresent(String.self, forKey: .avatarUrl)
        greeting = try c.decodeIfPresent(String.self, forKey: .greeting) ?? "Hi! How can we help?"
        palette = try c.decodeIfPresent(String.self, forKey: .palette)
        let colors = try? c.decodeIfPresent(ChatThemeColors.self, forKey: .colors)
        self.colors = colors.flatMap { $0.light.valid && $0.dark.valid ? $0 : nil }
    }

    public init(accent: String? = nil, teamName: String? = nil, avatarUrl: String? = nil, greeting: String = "Hi! How can we help?", palette: String? = nil, colors: ChatThemeColors? = nil) {
        self.accent = accent; self.teamName = teamName; self.avatarUrl = avatarUrl; self.greeting = greeting
        self.palette = palette; self.colors = colors
    }
}

public struct ChatPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var at: Date
}

/// The area the team marked on the shared screen, as fractions of its size.
public struct ChatHighlight: Sendable, Equatable {
    public var x, y, w, h: Double
}

/// Everything a chat screen draws. `status`: loading, ready, paused (trial over, unpaid), off, or offline.
/// A notice about how the customer writes: a warning for foul language, or the strict warning once it keeps happening.
public struct ChatConduct: Sendable, Equatable, Decodable {
    public init(level: String, strikes: Int, text: String) {
        self.level = level
        self.strikes = strikes
        self.text = text
    }

    /// `warning` or `strict`.
    public var level: String
    public var strikes: Int
    public var text: String

    public var strict: Bool { level == "strict" }
}

/// How far the picture, voice note or file being sent has got.
public struct ChatUpload: Sendable, Equatable {
    public var clientId: String
    public var percent: Int
}

public struct ChatSnapshot: Sendable, Equatable {
    public var status = "loading"
    public var theme = ChatTheme()
    public var dataSaver = false
    public var blockScreenshots = false
    public var conversation: ChatConversation?
    public var messages: [ChatMessage] = []
    public var earlier: [ChatConversation] = []
    public var agentTyping: String?
    public var hasOlder = false
    public var upload: ChatUpload?
    public var error: String?
    /// Screen sharing: `asked` (the team asked to see this app's screen) or `on` (sharing).
    public var screen: String?
    /// Who asked to see the screen.
    public var screenAskedBy: String?
    /// Where the team last pointed on the shared screen, as fractions of its width and height.
    public var point: ChatPoint?
    /// The customer's chat notification switch: when off, replies do not push to this phone.
    public var notify = true
    /// Set when the last message used foul language; show it to the customer, then clear it with `dismissConduct()`.
    public var conduct: ChatConduct?
    public var highlight: ChatHighlight?
    /// The latest picture of the team member's own screen, as a data URL.
    public var agentFrame: String?
    public var agentSharing = false

    public init() {}

    public func message(_ id: String?) -> ChatMessage? { id.flatMap { id in messages.first { $0.id == id } } }
}

/// Merges by id, swapping a pending copy for the stored one with the same clientId; stored first, by seq.
public func mergeChatMessages(_ a: [ChatMessage], _ b: [ChatMessage]) -> [ChatMessage] {
    var stored: [String: ChatMessage] = [:]
    var pending: [String: ChatMessage] = [:]
    for m in a + b {
        if m.pending == true { if let c = m.clientId { pending[c] = m } } else { stored[m.id] = m }
    }
    for m in stored.values { if let c = m.clientId { pending[c] = nil } }
    return stored.values.sorted { $0.seq < $1.seq } + pending.values.sorted { $0.at < $1.at }
}
