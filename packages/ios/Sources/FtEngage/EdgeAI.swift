import CryptoKit
import Foundation

/// Engage Edge AI: small models that run on the device and send only labels and scores, never text. The recipe is
/// in packages/contracts/EDGE_AI.md and every SDK reproduces it exactly.
public enum EdgeText {
    static let fold: [Unicode.Scalar: Character] = {
        var map: [Unicode.Scalar: Character] = [:]
        let groups: [(Character, String)] = [
            ("a", "àáâãäåāăąǎ"), ("e", "èéêëēĕėęěẹẽ"), ("i", "ìíîïĩīĭįịǐ"), ("o", "òóôõöōŏőọǒ"), ("u", "ùúûüũūŭůűųụǔ"),
            ("n", "ñńņňǹṅ"), ("s", "śŝşšṣ"), ("c", "çćĉċč"), ("y", "ýÿŷƴ"), ("b", "ɓ"), ("d", "ɗđ"), ("k", "ƙ"), ("g", "ĝğġģ"), ("z", "źżž"),
        ]
        for (base, letters) in groups { for s in letters.unicodeScalars { map[s] = base } }
        return map
    }()

    /// Lowercases, drops accents, turns digits into 0 and everything else that is not a to z into single spaces.
    public static func normalise(_ text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars {
            if (0x300...0x36F).contains(scalar.value) { continue }
            if let base = fold[scalar] { out.append(base); continue }
            switch scalar.value {
            case 0x30...0x39, 0x2022: out.append("0")
            case 0x61...0x7A: out.unicodeScalars.append(scalar)
            default: out.append(" ")
            }
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    public static func features(_ text: String) -> [String] {
        let n = normalise(text)
        let words = n.isEmpty ? [] : n.split(separator: " ").map(String.init)
        var out = words.map { "w:\($0)" }
        if words.count > 1 { for i in 0..<(words.count - 1) { out.append("b:\(words[i]) \(words[i + 1])") } }
        for w in words {
            let s = Array("<\(w)>")
            for size in [3, 4] where s.count >= size {
                for i in 0...(s.count - size) { out.append("c:" + String(s[i..<(i + size)])) }
            }
        }
        return out
    }

    public static func fnv1a(_ text: String) -> UInt32 {
        var h: UInt32 = 0x811C9DC5
        for byte in text.utf8 {
            h ^= UInt32(byte)
            h = h &* 0x01000193
        }
        return h
    }

    public static func buckets(_ text: String, size: Int) -> [Int] {
        features(text).map { Int(fnv1a($0) % UInt32(size)) }
    }
}

public struct Prediction: Sendable, Equatable {
    public let label: String
    public let confidence: Double
}

private let fallbackLabel = ["error-meaning": "unknown", "screen-kind": "other", "person-name": "other"]

/// A hashed n-gram linear classifier, weights stored as int8.
public final class TextModel: @unchecked Sendable {
    public let name: String
    public let version: Int
    public let labels: [String]
    private let size: Int
    private let scale: Double
    private let bias: [Double]
    private let minConfidence: Double
    private let weights: [Int8]

    public init(json: [String: Any]) throws {
        guard json["kind"] as? String == "ngram-linear", let name = json["name"] as? String, let labels = json["labels"] as? [String],
              let size = (json["buckets"] as? NSNumber)?.intValue, let scale = (json["scale"] as? NSNumber)?.doubleValue,
              let bias = json["bias"] as? [NSNumber], let b64 = json["weights"] as? String, let data = Data(base64Encoded: b64) else {
            throw EdgeModelError.badModel
        }
        guard data.count == size * labels.count else { throw EdgeModelError.badModel }
        self.name = name
        self.version = (json["version"] as? NSNumber)?.intValue ?? 0
        self.labels = labels
        self.size = size
        self.scale = scale
        self.bias = bias.map(\.doubleValue)
        self.minConfidence = (json["minConfidence"] as? NSNumber)?.doubleValue ?? 0
        self.weights = data.map { Int8(bitPattern: $0) }
    }

    public var tag: String { "\(name)@\(version)" }

    public func predict(_ text: String) -> Prediction {
        let n = labels.count
        let fallback = fallbackLabel[name] ?? labels.last ?? "other"
        let hits = EdgeText.buckets(text, size: size)
        if hits.isEmpty { return Prediction(label: fallback, confidence: 0) }
        var sums = [Int](repeating: 0, count: n)
        for k in hits { for j in 0..<n { sums[j] += Int(weights[k * n + j]) } }
        let z = (0..<n).map { Double(sums[$0]) * scale + bias[$0] }
        let top = z.max() ?? 0
        let e = z.map { Foundation.exp($0 - top) }
        let total = e.reduce(0, +)
        var best = 0
        for j in 1..<n where e[j] > e[best] { best = j }
        let confidence = e[best] / total
        return confidence < minConfidence ? Prediction(label: fallback, confidence: confidence) : Prediction(label: labels[best], confidence: confidence)
    }
}

public enum EdgeModelError: Error { case badModel }

/// Logistic regression over what happened on one screen visit.
public struct StruggleModel: Sendable {
    public let version: Int
    private let weights: [Double]
    private let bias: Double

    public init(json: [String: Any]) throws {
        guard json["kind"] as? String == "logistic", let w = json["weights"] as? [NSNumber], let b = (json["bias"] as? NSNumber)?.doubleValue else {
            throw EdgeModelError.badModel
        }
        version = (json["version"] as? NSNumber)?.intValue ?? 0
        weights = w.map(\.doubleValue)
        bias = b
    }

    public var tag: String { "struggle@\(version)" }

    public func score(_ f: [String: Double]) -> Double {
        func l(_ v: Double) -> Double { Foundation.log(1 + max(0, v)) }
        let x = [l(f["errors"] ?? 0), l(f["repeats"] ?? 0), l(f["backtracks"] ?? 0), l(f["edits"] ?? 0) / 3,
                 l(min(f["seconds"] ?? 0, 600)) / 6, l(min(f["idle"] ?? 0, 300)) / 6,
                 (f["same_error"] ?? 0) != 0 ? 1 : 0, (f["flow"] ?? 0) != 0 ? 1 : 0]
        var z = bias
        for i in 0..<min(x.count, weights.count) { z += weights[i] * x[i] }
        return 1 / (1 + Foundation.exp(-z))
    }
}

public let flowKinds: Set<String> = ["sign_in", "sign_up", "kyc", "otp", "payment", "transfer"]

private let greetingPattern = try! NSRegularExpression(
    pattern: "^(hi|hello|hey|dear|welcome|good morning|good afternoon|good evening|ẹ káàárọ̀|ina kwana|nnọọ)(?=[\\s,!.]|$)",
    options: [.caseInsensitive]
)
private let wordPattern = try! NSRegularExpression(pattern: "[\\p{L}'’-]+")

/// Masks words a person-name model reads as names: two or more in a row, or one right after a greeting.
public func maskNames(_ model: TextModel, _ text: String) -> String {
    let ns = text as NSString
    let words = wordPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range)
    let named = words.map { r -> Bool in
        let w = ns.substring(with: r)
        guard w.count >= 3, let first = w.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(first) else { return false }
        return model.predict(w).label == "name"
    }
    func joined(_ a: Int, _ b: Int) -> Bool {
        let start = words[a].location + words[a].length
        return ns.substring(with: NSRange(location: start, length: words[b].location - start)).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var out = ""
    var at = 0
    for i in words.indices where named[i] {
        let run = (i > 0 && named[i - 1] && joined(i - 1, i)) || (i + 1 < words.count && named[i + 1] && joined(i, i + 1))
        let before = ns.substring(to: words[i].location).trimmingCharacters(in: .whitespacesAndNewlines)
        let greeted = !before.isEmpty && i <= 3 && greetingPattern.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) != nil
        guard run || greeted else { continue }
        out += ns.substring(with: NSRange(location: at, length: words[i].location - at))
        out += String(repeating: "•", count: ns.substring(with: words[i]).unicodeScalars.count)
        at = words[i].location + words[i].length
    }
    return out + ns.substring(from: at)
}

/// What happened on the current screen visit, kept to score struggle.
public struct StruggleTracker: Sendable {
    private var visits: [(screen: String, at: Double)] = []
    private var seenErrors = Set<String>()
    private var errors = 0
    private var edits = 0
    private var sameError = false
    private var startedAt = 0.0
    private var changedAt = 0.0
    private var reported = false
    public var kind: String?

    public init() {}

    public mutating func enter(_ screen: String, at: Double) {
        visits = visits.filter { at - $0.at <= 300 } + [(screen, at)]
        errors = 0
        edits = 0
        startedAt = at
        changedAt = at
        reported = false
        kind = nil
    }

    public mutating func changed(at: Double) {
        edits += 1
        changedAt = at
    }

    public mutating func error(_ message: String, at: Double) {
        errors += 1
        changedAt = at
        if !seenErrors.insert(message).inserted { sameError = true }
    }

    public func input(at: Double) -> [String: Double] {
        let names = visits.map(\.screen)
        let screen = names.last
        var backtracks = 0
        if names.count > 2 { for i in 2..<names.count where names[i] == names[i - 2] && names[i] != names[i - 1] { backtracks += 1 } }
        return [
            "errors": Double(errors),
            "repeats": Double(max(0, names.filter { $0 == screen }.count - 1)),
            "backtracks": Double(backtracks),
            "edits": Double(edits),
            "seconds": max(0, at - startedAt),
            "idle": max(0, at - changedAt),
            "same_error": sameError ? 1 : 0,
            "flow": kind.map { flowKinds.contains($0) } == true ? 1 : 0,
        ]
    }

    /// True the first time on a visit that the score crosses the line.
    public mutating func crossed(_ score: Double) -> Bool {
        if reported || score < 0.7 { return false }
        reported = true
        return true
    }

    public mutating func forget() {
        visits = []
        seenErrors.removeAll()
        sameError = false
    }
}

public struct HelpText: Sendable, Equatable {
    public let title: String
    public let body: String
    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public let defaultHelp: [String: HelpText] = [
    "wrong_credentials": HelpText(title: "Trouble signing in?", body: "Check the details you typed, or reset your password or PIN."),
    "network": HelpText(title: "You seem to be offline", body: "Check your data or Wi-Fi, then try again. Nothing was lost."),
    "timeout": HelpText(title: "This is taking a while", body: "Your network may be slow. Wait a moment, then try again."),
    "server": HelpText(title: "It is not you, it is us", body: "Something failed on our side. Please try again in a few minutes."),
    "insufficient_funds": HelpText(title: "Not enough money for this", body: "Add money to your account or try a smaller amount."),
    "validation": HelpText(title: "Something needs fixing", body: "Check the field marked in red, then try again."),
    "blocked": HelpText(title: "This is on hold", body: "For your safety this was stopped. Contact support to sort it out."),
    "expired": HelpText(title: "That has expired", body: "Ask for a new code or sign in again to carry on."),
    "unknown": HelpText(title: "Need a hand?", body: "It looks like this is not going smoothly. Our support team can help."),
]

public struct EdgeModels: Sendable {
    public var errors: TextModel?
    public var screens: TextModel?
    public var names: TextModel?
    public var struggle: StruggleModel?
    public var help: [String: HelpText] = defaultHelp
}

private let modelNames = ["error-meaning", "screen-kind", "person-name", "struggle"]

private func sha256Hex(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

/// Fetches the manifest, downloads any model that changed, checks each file's SHA-256 against the manifest and keeps
/// it on the device. Works offline from what was kept. A 403 means the project turned Edge AI off, so everything kept
/// is removed.
public func loadModels(
    manifest: () async throws -> (Int, String?),
    model: (String, Int) async -> String?,
    storage: EngageStorage
) async -> EdgeModels? {
    var raw: String?
    if let (status, body) = try? await manifest() {
        if status == 403 {
            for n in modelNames + ["manifest"] { storage.set("ai.\(n)", nil) }
            return nil
        }
        if status == 200, let body {
            raw = body
            storage.set("ai.manifest", body)
        }
    }
    guard let text = raw ?? storage.get("ai.manifest"), let data = text.data(using: .utf8),
          let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    var models = EdgeModels()
    for case let entry as [String: Any] in doc["models"] as? [Any] ?? [] {
        guard let name = entry["name"] as? String, let want = entry["sha256"] as? String, let version = (entry["version"] as? NSNumber)?.intValue else { continue }
        var file = storage.get("ai.\(name)")
        if file == nil || sha256Hex(file!) != want {
            file = await model(name, version)
            guard let fetched = file, sha256Hex(fetched) == want else { continue }
            storage.set("ai.\(name)", fetched)
        }
        guard let body = file?.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { continue }
        switch name {
        case "error-meaning": models.errors = try? TextModel(json: json)
        case "screen-kind": models.screens = try? TextModel(json: json)
        case "person-name": models.names = try? TextModel(json: json)
        case "struggle": models.struggle = try? StruggleModel(json: json)
        default: continue
        }
    }
    for (code, value) in doc["help"] as? [String: Any] ?? [:] {
        if let v = value as? [String: Any], let title = v["title"] as? String, let body = v["body"] as? String {
            models.help[code] = HelpText(title: title, body: body)
        }
    }
    return models
}

/// What the on-device help agent is told. The same words on every platform.
public let helpInstructions = "You help people using a mobile or web app. A screen just showed them an error. In at most two short sentences, in the same language as the error, say what it most likely means and what to do next. Use only the guidance given. Never ask for, repeat or mention passwords, PINs, one-time codes, card numbers or account numbers. If you are unsure, suggest contacting support."

public let codeWords: [String: String] = [
    "wrong_credentials": "the details typed were not accepted",
    "network": "the device is offline or the network is weak",
    "timeout": "the request took too long",
    "server": "the app had a problem on its side",
    "insufficient_funds": "there is not enough money for this",
    "validation": "a field needs fixing",
    "blocked": "it was blocked, declined or locked",
    "expired": "a code, link or session expired",
    "unknown": "not clear",
]

public func helpPrompt(_ message: String, _ code: String, _ help: HelpText) -> String {
    "Error: \(message)\nMeaning: \(codeWords[code] ?? codeWords["unknown"]!)\nGuidance: \(help.title). \(help.body)"
}

private let numbersPattern = try! NSRegularExpression(pattern: "\\d[\\d\\s-]{3,}\\d|\\d{4,}")
private let tailWordPattern = try! NSRegularExpression(pattern: "\\s+\\S*$")

/// Keeps a model's answer short and plain, or nil when it cannot be shown.
public func cleanAnswer(_ text: String?) -> String? {
    let t = (text ?? "").components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    let ns = t as NSString
    if t.isEmpty || numbersPattern.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) != nil { return nil }
    if ns.length <= 320 { return t }
    let head = ns.substring(to: 317)
    let cut = tailWordPattern.stringByReplacingMatches(in: head, range: NSRange(location: 0, length: (head as NSString).length), withTemplate: "")
    return cut + "..."
}

/// A language model that runs on the device.
public protocol OnDeviceModel: Sendable {
    func answer(instructions: String, prompt: String) async throws -> String?
}

public struct Explanation: Sendable, Equatable {
    public let code: String
    public let title: String
    public let answer: String
    /// `device_model` when the device's own language model wrote the answer, `prepared` for the project's help text.
    public let source: String
}

/// Explains an error in plain words: the device's language model when it has one, the prepared help otherwise.
public func explainError(_ message: String, models: EdgeModels?, model: OnDeviceModel?, timeout: TimeInterval = 8) async -> Explanation {
    let hidden = hideNames(message)
    let masked = models?.names.map { maskNames($0, hidden) } ?? hidden
    let code = models?.errors?.predict(message).label ?? "unknown"
    let help = models?.help[code] ?? defaultHelp[code] ?? defaultHelp["unknown"]!
    let prepared = Explanation(code: code, title: help.title, answer: help.body, source: "prepared")
    guard let model else { return prepared }
    let prompt = helpPrompt(masked, code, help)
    let written: String? = await withTaskGroup(of: String?.self) { group in
        group.addTask { (try? await model.answer(instructions: helpInstructions, prompt: prompt)) ?? nil }
        group.addTask {
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
    guard let clean = cleanAnswer(written) else { return prepared }
    return Explanation(code: code, title: help.title, answer: clean, source: "device_model")
}
