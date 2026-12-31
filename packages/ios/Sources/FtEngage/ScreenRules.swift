import Foundation

private let key = "screen.strict"
private let retryAfter: TimeInterval = 30
private let refreshAfter: TimeInterval = 3600

func readScreenSettings(_ body: Data) -> Bool? {
    guard let reply = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let value = reply["strictMasking"] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
    return value.boolValue
}

struct ScreenRules {
    private var value: Bool?
    private var asked: Date?
    private var missing = false
    var wanted = false

    init(storage: EngageStorage) { value = storage.get(key).map { $0 != "off" } }

    var known: Bool { value != nil }
    var strict: Bool { value ?? true }

    mutating func claim(_ now: Date) -> Bool {
        if missing { return false }
        if let asked, now.timeIntervalSince(asked) < (known ? refreshAfter : retryAfter) { return false }
        asked = now
        return true
    }

    mutating func answer(_ status: Int, _ body: Data, storage: EngageStorage) {
        missing = status == 404
        guard status == 200, let told = readScreenSettings(body) else { return }
        value = told
        storage.set(key, told ? "on" : "off")
    }
}
