import Foundation

/// What is painted over in a real-screen frame before it leaves the device.
public enum PrivacyLevel: String, Sendable {
    /// The screen as it was, with only sensitive values covered: passwords, PINs, codes and identity, card and account numbers.
    case sensitive
    /// Text inputs, secure fields, anything marked sensitive, web views, video and any visible text holding personal data.
    case inputs
    /// Everything above and all text.
    case text
    /// Everything above and all images.
    case structure
}

/// Why a frame was taken.
public enum FrameReason: String, Sendable {
    case screen, error, change
    case beforeError = "before_error"
}

/// The version of the masking rules, sent with every frame.
public let maskingVersion = 3

/// How real-screen frames are taken and sent. Replay is off until you pass one in `EngageConfig.frames`.
public struct FrameConfig: Sendable {
    public var level: PrivacyLevel
    public var width: CGFloat
    public var maxPerVisit: Int
    public var minGap: TimeInterval
    public var dailyBytes: Int
    public var everythingOnMobileData: Bool
    public var maskBudget: TimeInterval
    public init(level: PrivacyLevel = .sensitive, width: CGFloat = 360, maxPerVisit: Int = 120, minGap: TimeInterval = 0.5,
                dailyBytes: Int = 30 * 1024 * 1024, everythingOnMobileData: Bool = true, maskBudget: TimeInterval = 0.5) {
        self.level = level
        self.width = width
        self.maxPerVisit = maxPerVisit
        self.minGap = minGap
        self.dailyBytes = dailyBytes
        self.everythingOnMobileData = everythingOnMobileData
        self.maskBudget = maskBudget
    }
}

/// A masked frame ready to send.
public struct CapturedFrame: Sendable {
    public let bytes: Data
    public let mime: String
    public let width: Int
    public let height: Int
    public let hash: String
    /// Where placeholders were drawn, for replay to animate over them.
    public let masks: [MaskShape]
    public init(bytes: Data, mime: String, width: Int, height: Int, hash: String, masks: [MaskShape] = []) {
        self.masks = masks
        self.bytes = bytes
        self.mime = mime
        self.width = width
        self.height = height
        self.hash = hash
    }
}

/// A 64-bit average hash of 64 grey values, as 16 hex characters.
public func averageHash(_ grey: [Int]) -> String {
    precondition(grey.count == 64)
    let mean = Double(grey.reduce(0, +)) / 64
    var bits: UInt64 = 0
    for v in grey { bits = (bits << 1) | (Double(v) >= mean ? 1 : 0) }
    return String(format: "%016llx", bits)
}

public func hashDistance(_ a: String, _ b: String) -> Int {
    guard let x = UInt64(a, radix: 16), let y = UInt64(b, radix: 16) else { return 64 }
    return (x ^ y).nonzeroBitCount
}

func newFrameId() -> String { "f" + (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }

func newReplaySid() -> String { "s" + (0..<4).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }

/// Sends frames within the data rules: error frames at once, the rest only on Wi-Fi unless allowed, never more than
/// the daily budget, and nothing at all once the server says replay is off.
actor FrameUploader {
    private let storage: EngageStorage
    private let now: @Sendable () -> Date
    private let post: @Sendable ([String: Any]) async -> Int?
    private let unmetered: @Sendable () -> Bool
    private let config: FrameConfig
    private var waiting: [(id: String, body: [String: Any])] = []
    private var sent = Set<String>()
    private(set) var disabled = false

    init(storage: EngageStorage, now: @escaping @Sendable () -> Date, config: FrameConfig,
         unmetered: @escaping @Sendable () -> Bool, post: @escaping @Sendable ([String: Any]) async -> Int?) {
        self.storage = storage
        self.now = now
        self.config = config
        self.unmetered = unmetered
        self.post = post
    }

    var waitingCount: Int { waiting.count }

    func add(_ id: String, _ body: [String: Any], urgent: Bool) async {
        guard !disabled else { return }
        if urgent {
            _ = await send(id, body)
            return
        }
        waiting.append((id, body))
        if waiting.count > 30 { waiting.removeFirst(waiting.count - 30) }
        await pump()
    }

    func sendNow(_ id: String) async {
        guard let i = waiting.firstIndex(where: { $0.id == id }) else { return }
        let item = waiting.remove(at: i)
        _ = await send(item.id, item.body)
    }

    func pump() async {
        guard !disabled, !waiting.isEmpty, config.everythingOnMobileData || unmetered() else { return }
        while let first = waiting.first {
            guard await send(first.id, first.body) else { return }
            if !waiting.isEmpty { waiting.removeFirst() }
        }
    }

    func clear() { waiting.removeAll() }

    private func send(_ id: String, _ body: [String: Any]) async -> Bool {
        if sent.contains(id) { return true }
        let size = ((body["data"] as? String)?.count ?? 0) * 3 / 4
        let day = String(ISO8601DateFormatter.engage.string(from: now()).prefix(10))
        var used = 0
        if let saved = storage.get("frames.budget"), saved.hasPrefix(day + ":") { used = Int(saved.dropFirst(11)) ?? 0 }
        if used + size > config.dailyBytes { return true }
        let status = await post(body)
        if status == 403 {
            disabled = true
            waiting.removeAll()
            return false
        }
        guard let status, status < 500, status != 429 else { return false }
        storage.set("frames.budget", "\(day):\(used + size)")
        sent.insert(id)
        return true
    }
}

final class FramePost: @unchecked Sendable {
    var send: (@Sendable ([String: Any]) async -> Int?)?
}

/// Collects replay events into chunks for `POST /v1/replay`.
struct ReplayChunks {
    private(set) var sid = newReplaySid()
    private var started: Date?
    private var seq = 0
    private var events: [[String: Any]] = []
    private var total = 0

    mutating func add(_ event: [String: Any], at: Date) -> Bool {
        if started == nil { started = at }
        let t = Int(at.timeIntervalSince(started!) * 1000)
        guard t >= 0, t <= 86_400_000, total < 5000 else { return false }
        events.append(event.merging(["t": t]) { $1 })
        total += 1
        return true
    }

    var pending: Int { events.count }

    /// Flags the latest tap still waiting to be sent as the one that completed a rage burst.
    mutating func markRage() {
        guard let i = events.lastIndex(where: { $0["k"] as? String == "tap" }) else { return }
        events[i]["rage"] = true
    }

    mutating func take(installId: String, platform: String, end: Bool = false) -> [String: Any]? {
        guard let started, !events.isEmpty else { return nil }
        let batch = Array(events.prefix(100))
        events.removeFirst(batch.count)
        var chunk: [String: Any] = ["installId": installId, "sid": sid, "seq": seq, "startedAt": ISO8601DateFormatter.engage.string(from: started),
                                    "platform": platform, "events": batch]
        if end && events.isEmpty { chunk["end"] = true }
        seq += 1
        return chunk
    }

    mutating func restart() {
        sid = newReplaySid()
        started = nil
        seq = 0
        events = []
        total = 0
    }
}
