import Foundation

private let failedEvents: Set<String> = ["payment.failed", "payment_failed", "checkout.payment_failed"]
private let paidEvents: Set<String> = ["payment.succeeded", "payment.completed", "payment_succeeded", "checkout.completed"]
private let day: TimeInterval = 24 * 3600

/// Keeps to the console's attention limits on the device, also offline: the daily pop-up limit, screens where
/// nothing shows, and promotions held after a failed payment. Its owner guards it against threads.
struct InAppCalm {
    private static let key = "inapp.calm"
    private let storage: EngageStorage
    private let now: @Sendable () -> Date
    private var cap: Int?
    private var hold: TimeInterval?
    private var marked: Set<String> = []
    private var popups: [Date] = []
    private var failedAt: Date?
    var appScreens: Set<String> = []
    var screen: String?

    init(storage: EngageStorage, now: @escaping @Sendable () -> Date) {
        self.storage = storage
        self.now = now
        read(storage.get("inapp.messages"))
        if let saved = Self.object(storage.get(Self.key)) {
            popups = (saved["popups"] as? [Double] ?? []).map { Date(timeIntervalSince1970: $0) }
            failedAt = (saved["failedAt"] as? Double).map { Date(timeIntervalSince1970: $0) }
        }
    }

    var sensitive: Bool { screen.map { marked.contains($0) || appScreens.contains($0) } ?? false }

    private var held: Bool {
        guard let hold, let failedAt else { return false }
        return now().timeIntervalSince(failedAt) < hold
    }

    func allowsPopup(essential: Bool) -> Bool {
        if sensitive { return false }
        if essential { return true }
        let since = now().addingTimeInterval(-day)
        return !held && (cap.map { limit in popups.filter { $0 > since }.count < limit } ?? true)
    }

    func allowsSlot(essential: Bool) -> Bool { !sensitive && (essential || !held) }

    /// The rules that came with the feed. A feed without them lifts them.
    mutating func read(_ feed: String?) {
        let rules = Self.object(feed)?["calm"] as? [String: Any] ?? [:]
        cap = (rules["popupDailyCap"] as? Int).flatMap { $0 > 0 ? $0 : nil }
        hold = (rules["paymentHoldHours"] as? Int).flatMap { $0 > 0 ? TimeInterval($0) * 3600 : nil }
        marked = Set(rules["sensitiveScreens"] as? [String] ?? [])
    }

    /// True when `event` started or ended a hold.
    mutating func note(_ event: String) -> Bool {
        if failedEvents.contains(event) {
            paymentFailed()
            return true
        }
        guard paidEvents.contains(event), failedAt != nil else { return false }
        failedAt = nil
        save()
        return true
    }

    mutating func paymentFailed() {
        failedAt = now()
        save()
    }

    mutating func popupShown() {
        let t = now()
        popups = popups.filter { $0 > t.addingTimeInterval(-day) } + [t]
        save()
    }

    mutating func forget() {
        read(nil)
        popups = []
        failedAt = nil
        storage.set(Self.key, nil)
    }

    private static func object(_ text: String?) -> [String: Any]? {
        text?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private func save() {
        var saved: [String: Any] = ["popups": popups.map(\.timeIntervalSince1970)]
        saved["failedAt"] = failedAt?.timeIntervalSince1970
        storage.set(Self.key, (try? JSONSerialization.data(withJSONObject: saved)).flatMap { String(data: $0, encoding: .utf8) })
    }
}
