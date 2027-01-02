import Foundation

public let ftEngageSdkVersion = "0.45.2"

public protocol EngageTransport: Sendable {
    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int
}

public struct URLSessionTransport: EngageTransport {
    public init() {}
    public func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = body
        let (_, response) = try await URLSession.shared.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }
}

/// A transport that can also read, used for the in-app feed.
public protocol EngageReader: Sendable {
    func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data)
}

/// A transport that can post and read the reply, used for integrity reports.
public protocol EngageExchanger: Sendable {
    func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data)
}

extension URLSessionTransport: EngageExchanger {
    public func exchange(_ url: URL, headers: [String: String], body: Data) async throws -> (Int, Data) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

extension URLSessionTransport: EngageReader {
    public func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

public protocol EngageStorage: AnyObject, Sendable {
    func get(_ key: String) -> String?
    func set(_ key: String, _ value: String?)
}

public final class DefaultsStorage: EngageStorage, @unchecked Sendable {
    private let defaults: UserDefaults
    public init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func get(_ key: String) -> String? { defaults.string(forKey: "ft_engage.\(key)") }
    public func set(_ key: String, _ value: String?) { defaults.set(value, forKey: "ft_engage.\(key)") }
}

public enum EngageError: Error { case secretKey }

/// What reading a screen found.
public enum ContentChange: Sendable, Equatable {
    case none
    case changed
    case error(String)
}

public struct EngageConfig: Sendable {
    public var publicKey: String
    public var endpoint: URL
    public var appVersion: String?
    public var appId: String?
    public var batchSize = 20
    public var maxQueue = 1000
    public var sessionTimeout: TimeInterval = 30 * 60
    public var platform = "ios"
    /// When true, nothing is collected, queued or sent until `setConsent(true)`.
    public var requireConsent = false
    /// In-app messages built in the console. Draw them with `FtEngageInApp.attach` or your own UI.
    public var inAppMessages = true
    /// Send the app's brand colours, font names and shapes so the console can preview messages in them. On by default;
    /// false stops the upload, messages still match your app.
    public var shareDesign = true
    /// Real-screen frames and replay, masked on the device. Off until set.
    public var frames: FrameConfig?
    /// Engage Edge AI: models on the device that read what a screen is for, what an error means and when the person
    /// is struggling, and mask names. Only labels and scores are sent, never text. Off until set.
    public var ai = false
    /// App integrity: checks the device and the app once a day and reports a risk score, with App Attest where the
    /// device supports it. Off until set.
    public var integrity = false
    /// The live socket (`wss://.../v1/graphql/ws`) for support chat replies the moment they are sent.
    public var liveEndpoint: URL?
    /// Send each flush as one GraphQL Sync request (default). False keeps the older one-request-per-kind REST calls.
    public var sync = true
    /// Your bundle id, to detect a repackaged app.
    public var bundleId: String?
    /// On a first open with no other signal, ask the server for a probable match with a recent link click (same network and OS version within 30 minutes), so a link tapped before installing can still open the right screen. False turns it off.
    public var probableMatching = true
    /// Seal every call to the API. On by default; falls back to plain calls only when the server has no key.
    public var encrypt = true
    /// Never send plain: a server without a key fails the call. Off by default. Seals even when `encrypt` is false.
    public var requireSealed = false
    /// Server public keys (base64) the app accepts; setting any also requires sealing. See docs/PROTOCOL.md.
    public var pinnedServerKeys: [String] = []
    public var seal: SealPolicy { SealPolicy(requireSealed: requireSealed, pinnedServerKeys: pinnedServerKeys) }
    public init(publicKey: String, endpoint: URL, appVersion: String? = nil, appId: String? = nil, requireConsent: Bool = false) {
        self.publicKey = publicKey
        self.endpoint = endpoint
        self.appVersion = appVersion
        self.appId = appId
        self.requireConsent = requireConsent
    }
}

/// FT.Engage for iOS. Follows the shared SDK protocol in docs/PROTOCOL.md.
public actor FtEngage {
    public let config: EngageConfig
    /// Decides which in-app message to show, or nil when `inAppMessages` is off.
    public nonisolated let inApp: InAppEngine?
    public nonisolated let trail = Trail()
    nonisolated let deepLinks = DeepLinkState()
    let storage: EngageStorage
    let transport: EngageTransport
    let now: @Sendable () -> Date
    public private(set) var installId: String
    /// Proves requests come from this install. Keep it out of logs and never send it anywhere but your FT.Engage endpoint.
    public private(set) var deviceSecret: String
    private var queue: [[String: Any]] = []
    private var pendingRegister: [String: Any]?
    /// What this app draws, told to the server with the in-app feed. Nil until something here draws in-app messages.
    private var renderer: Int?
    private var slots: [EngageSlotSeen] = []
    private var slotsDue: Task<Bool, Never>?
    private var reportingLook: Task<Bool, Never>?
    private var pendingIdentify: [String: Any]?
    private var pendingLogout = false
    private var syncOff = false
    private var pendingInstallSource: [String: Any]?
    private var pendingIssues: [[String: Any]] = []
    private var pendingConsents: [[String: Any]] = []
    private var userId: String?
    private var consent: String?
    private var openedSends = Set<String>()
    private var replay = ReplayChunks()
    private let uploader: FrameUploader?
    private let framePost = FramePost()
    private var replayOff = false
    /// The project's switch to show amounts in replay. Amounts are hidden until the server says otherwise.
    public private(set) var showAmounts = false
    private var framesThisVisit = 0
    private var lastFrameAt = Date.distantPast
    private var lastHash: String?
    private var lastClean: String?
    private let network = NetworkWatch()
    private var failures = 0
    private var retryAt = Date.distantPast
    private var sid: String?
    private var lastActivity = Date.distantPast
    private var screenName: String?
    private var fingerprint: String?
    private var contentOnScreen = 0
    private var shownErrors = Set<String>()
    private var reported: [String: Date] = [:]
    private var reportedInSession = 0
    private var taps: [(x: Double, y: Double, at: Date)] = []
    private var raging = false
    /// The Edge AI models in use, or nil until they load or when Edge AI is off.
    public private(set) var ai: EdgeModels?
    private var struggle = StruggleTracker()
    private var lastCode: String?

    /// An app that requires sealing gets it whatever transport it passed in, or init throws.
    private static func sealedTransport(_ given: EngageTransport, _ config: EngageConfig) throws -> EngageTransport {
        if config.seal.isRequired {
            let base: EngageTransport = (given as? SealedTransport)?.inner ?? given
            guard let inner = base as? SealedTransport.Inner else { throw EnvelopeError.unsupportedTransport }
            return SealedTransport(inner: inner, endpoint: config.endpoint, policy: config.seal)
        }
        return given is URLSessionTransport && config.encrypt ? SealedTransport(endpoint: config.endpoint) : given
    }

    public init(config: EngageConfig, storage: EngageStorage = DefaultsStorage(), transport: EngageTransport = URLSessionTransport(), now: @escaping @Sendable () -> Date = { Date() }, unmetered: (@Sendable () -> Bool)? = nil) throws {
        guard config.publicKey.hasPrefix("pk_test_") || config.publicKey.hasPrefix("pk_live_") else { throw EngageError.secretKey }
        self.config = config
        self.storage = storage
        self.transport = try Self.sealedTransport(transport, config)
        self.now = now
        inApp = config.inAppMessages ? InAppEngine(storage: storage, now: now) : nil
        let network = self.network
        let poster = framePost
        let onWifi = unmetered ?? { network.isUnmetered }
        uploader = config.frames.map { frames in
            FrameUploader(storage: storage, now: now, config: frames, unmetered: onWifi,
                          post: { body in await poster.send?(body) })
        }
        let id = storage.get("install") ?? Ids.install()
        storage.set("install", id)
        installId = id
        deviceSecret = keptDeviceSecret(storage)
        screenRules = ScreenRules(storage: storage)
        userId = storage.get("user")
        renderer = storage.get("inapp.renderer") == String(inAppRenderer) ? inAppRenderer : nil
        slots = EngageSlotSeen.load(storage.get("slots.seen"))
        consent = storage.get("consent")
        pendingInstallSource = storage.get("install_source").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if let data = storage.get("queue")?.data(using: .utf8), let saved = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] { queue = saved }
        if let data = storage.get("issues")?.data(using: .utf8), let saved = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] { pendingIssues = saved }
        if let data = storage.get("consents")?.data(using: .utf8), let saved = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] { pendingConsents = saved }
        let registration = Self.registration(id, config, storage)
        if storage.get("registered") != Self.encode(registration) { pendingRegister = registration }
        let consented = !config.requireConsent || storage.get("consent") == "granted"
        if consented, let crash = storage.get("crash")?.data(using: .utf8), var props = try? JSONSerialization.jsonObject(with: crash) as? [String: Any] {
            let at = props.removeValue(forKey: "at") as? String ?? ISO8601DateFormatter.engage.string(from: now())
            var event: [String: Any] = ["eventId": Ids.event(), "name": "app.error", "installId": id, "at": at, "props": props]
            event["userId"] = userId
            queue.append(event)
            storage.set("crash", nil)
            storage.set("queue", Self.encode(queue))
        }
        inApp?.setConsented(consented)
        framePost.send = { [weak self] body in await self?.postStatus("/v1/replay/frames", body) }
        inApp?.bind(
            report: { [weak self] name, props in Task { await self?.track(name, props) } },
            fetch: { [weak self] in await self?.fetchInApp() }
        )
        if config.ai { Task { [weak self] in await self?.loadAi() } }
        if config.integrity {
            let bundleId = config.bundleId
            Task { [weak self] in
                await self?.setIntegrity(checks: { IOSIntegrity.checks(bundleId: bundleId) }, token: AppAttest.supported ? AppAttest() : nil)
                await self?.checkIntegrity()
            }
        }
    }

    /// The device checks to report. The iOS ones by default.
    public var integrityChecks: @Sendable () -> [String] = { IOSIntegrity.checks() }
    /// A platform attestation for integrity reports. App Attest where the device supports it.
    public var integrityToken: IntegrityTokenProvider? = AppAttest.supported ? AppAttest() : nil

    public func setIntegrity(checks: @escaping @Sendable () -> [String], token: IntegrityTokenProvider?) {
        integrityChecks = checks
        integrityToken = token
    }

    /// Checks the device and the app, gets a one-time challenge from FT.Engage, adds a platform attestation when one
    /// is set up, and reports it. At most once a day unless forced. Sends `app.integrity` when the risk band changes.
    @discardableResult
    public func checkIntegrity(force: Bool = false) async -> IntegrityResult? {
        guard canCollect, let reader = transport as? EngageReader else { return nil }
        let t = now()
        let last = Double(storage.get("integrity.at") ?? "0") ?? 0
        if !force && t.timeIntervalSince1970 - last < 86_400 { return nil }
        await flush(force: true)
        var seen = Set<String>()
        let checks = integrityChecks().filter { seen.insert($0).inserted }
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret, "content-type": "application/json"]
        headers["x-engage-app"] = config.appId
        guard let (status, data) = try? await reader.get(URL(string: base + "/v1/integrity/challenge?installId=" + installId)!, headers: headers), status == 200,
              let nonce = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["nonce"] as? String else { return nil }
        let token = await integrityToken?.token(nonce: nonce, storage: storage)
        var body: [String: Any] = ["installId": installId, "platform": "ios", "nonce": nonce, "checks": checks, "risk": riskOf(checks), "sdkVersion": ftEngageSdkVersion]
        body["token"] = token
        var risk = riskOf(checks)
        var verified = false
        if let sent = try? await (transport as? EngageExchanger)?.exchange(URL(string: base + "/v1/integrity")!, headers: headers, body: JSONSerialization.data(withJSONObject: body)),
           sent.0 == 200, let reply = try? JSONSerialization.jsonObject(with: sent.1) as? [String: Any] {
            risk = (reply["risk"] as? Int) ?? risk
            verified = reply["verified"] as? Bool == true
            if verified, token?["kind"] as? String == "app_attest" { storage.set("integrity.attested", "yes") }
        } else if (transport as? EngageExchanger) == nil {
            _ = try? await post("/v1/integrity", body)
        }
        let band = bandOf(risk)
        storage.set("integrity.at", String(t.timeIntervalSince1970))
        if storage.get("integrity.band") != band {
            storage.set("integrity.band", band)
            track("app.integrity", ["risk": risk, "band": band, "checks": checks.isEmpty ? "none" : checks.joined(separator: ","), "verified": verified])
        }
        return IntegrityResult(risk: risk, band: band, checks: checks, verified: verified)
    }

    /// Downloads the Edge AI models the project allows, checks them and keeps them for offline use.
    @discardableResult
    public func loadAi() async -> EdgeModels? {
        guard let reader = transport as? EngageReader else { return nil }
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        let get: (String) async throws -> (Int, String?) = { path in
            let (status, data) = try await reader.get(URL(string: base + path)!, headers: headers)
            return (status, status == 200 ? String(data: data, encoding: .utf8) : nil)
        }
        ai = await loadModels(
            manifest: { try await get("/v1/models") },
            model: { name, version in (try? await get("/v1/models/\(name)/\(version)"))?.1 },
            storage: storage
        )
        return ai
    }

    /// Explains an error the person sees, in plain words. Uses Apple's on-device model where the device has Apple
    /// Intelligence, or the model you pass, and the project's prepared help otherwise. Nothing leaves the device.
    public func explain(_ message: String, model: OnDeviceModel? = AppleModel.available) async -> Explanation {
        await explainError(redactText(message, max: 200) ?? message, models: ai, model: model)
    }

    private func checkStruggle(here: Bool) {
        guard let model = ai?.struggle, screenName != nil, let sid else { return }
        let score = model.score(struggle.input(at: now().timeIntervalSince1970))
        guard struggle.crossed(score) else { return }
        let code = lastCode ?? "unknown"
        var props: [String: Any] = ["sid": sid, "score": (score * 1000).rounded() / 1000, "ai_v": model.tag, "ai_code": code]
        props["ai_kind"] = struggle.kind
        enqueue("ui.struggle", props)
        if here, let help = ai?.help[code] { inApp?.offerHelp(code: code, help: help) }
    }

    /// The live in-app messages for this install, as the server sends them, or nil when they cannot be read.
    public func fetchInApp() async -> String? {
        guard canCollect, let reader = transport as? EngageReader else { return nil }
        await flush(force: true)
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/v1/in-app?installId=" + installId + (renderer.map { "&renderer=\($0)" } ?? "")) else { return nil }
        var headers = ["authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        guard let (status, data) = try? await reader.get(url, headers: headers), status == 200 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Says this app draws adaptive designs and slots, so the server sends it slot messages. `FtEngageInApp.attach` and
    /// `EngageSlot` call it; call it yourself only if you draw slots your own way.
    public func drawsInApp() async {
        guard renderer != inAppRenderer, let inApp else { return }
        renderer = inAppRenderer
        storage.set("inapp.renderer", String(inAppRenderer))
        await inApp.refresh(force: true)
    }

    /// Tells FT.Engage the app's brand colours, type and shape, so the console can preview messages in them. Sent only
    /// when it changed, at most once a day, and never without consent or with `shareDesign` off. The last light and
    /// dark colours seen are kept and sent together. True when the server took this report.
    @discardableResult
    public func reportAppLook(_ look: EngageAppLook) async -> Bool {
        guard config.shareDesign, canCollect else { return false }
        let before = reportingLook
        let task = Task { () -> Bool in
            _ = await before?.value
            return await self.sendLook(look)
        }
        reportingLook = task
        return await task.value
    }

    private func sendLook(_ look: EngageAppLook) async -> Bool {
        var kept = stored("app_look")
        let light = look.light ?? kept["light"] as? [String: String]
        let dark = look.dark ?? kept["dark"] as? [String: String]
        guard canCollect, var body = look.body(light: light, dark: dark) else { return false }
        body.merge(about()) { $1 }
        kept["light"] = light
        kept["dark"] = dark
        storage.set("app_look", Self.encode(kept))
        let version = "\(config.appVersion ?? "")|\(ftEngageSdkVersion)"
        let encoded = Self.encode(body)
        let t = now().timeIntervalSince1970
        if kept["stopped"] as? String == version || kept["sent"] as? String == encoded { return false }
        if let at = kept["at"] as? Double, t - at < 86_400 { return false }
        let outcome = await sendReport("/v1/app-look", body)
        if outcome == .retry { return false }
        if outcome == .unsupported {
            kept["stopped"] = version
        } else {
            kept["sent"] = encoded
            kept["at"] = t
        }
        storage.set("app_look", Self.encode(kept))
        return outcome == .sent
    }

    /// Records a slot this app has shown and reports the list, which replaces this install's last report. Sent when a
    /// slot or its screen is new, otherwise at most once a day. Slots that appear together go in one report. True
    /// when the server took a report.
    @discardableResult
    public func slotSeen(_ id: String, screen: String? = nil, width: Double? = nil, height: Double? = nil) async -> Bool {
        guard canCollect, InAppEngine.isSlotId(id) else { return false }
        func size(_ v: Double?) -> Int? { v.flatMap { $0.isFinite && $0 >= 1 ? min(4000, Int($0.rounded())) : nil } }
        let before = slots.first { $0.id == id }
        var seen = EngageSlotSeen(id: id, screen: (screen ?? screenName).map { String($0.prefix(100)) }, width: size(width) ?? before?.width, height: size(height) ?? before?.height)
        if seen.screen?.isEmpty == true { seen.screen = nil }
        slots.removeAll { $0.id == id }
        slots.append(seen)
        if slots.count > 20 { slots.removeFirst(slots.count - 20) }
        if let due = slotsDue { return await due.value }
        let due = Task { () -> Bool in
            try? await Task.sleep(nanoseconds: 500_000_000)
            return await self.sendSlots()
        }
        slotsDue = due
        return await due.value
    }

    private func sendSlots() async -> Bool {
        slotsDue = nil
        guard canCollect, !slots.isEmpty else { return false }
        let list = slots.sorted { $0.id < $1.id }
        storage.set("slots.seen", EngageSlotSeen.save(list))
        let kept = stored("slots.report")
        let version = "\(config.appVersion ?? "")|\(ftEngageSdkVersion)"
        // Sizes move with the window, so only a new slot or screen is worth sending before the day is out.
        let sent = list.map { "\($0.id) \($0.screen ?? "")" }.joined(separator: "\n")
        let t = now().timeIntervalSince1970
        if kept["stopped"] as? String == version { return false }
        if kept["sent"] as? String == sent, let at = kept["at"] as? Double, t - at < 86_400 { return false }
        var body = about()
        body["v"] = 1
        body["slots"] = list.map(\.json)
        // The server refuses a report from an install it does not know yet.
        if pendingRegister != nil { await flush(force: true) }
        let outcome = await sendReport("/v1/slots", body)
        if outcome == .retry { return false }
        let mark: [String: Any] = outcome == .unsupported ? ["stopped": version] : ["sent": sent, "at": t]
        storage.set("slots.report", Self.encode(mark))
        return outcome == .sent
    }

    private func stored(_ key: String) -> [String: Any] {
        storage.get(key)?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    private func about() -> [String: Any] {
        #if DEBUG
        let build = "debug"
        #else
        let build = "release"
        #endif
        var about: [String: Any] = ["installId": installId, "platform": "ios", "sdk": "ios", "sdkVersion": ftEngageSdkVersion, "build": build]
        if let v = config.appVersion, v.range(of: "^[A-Za-z0-9._+-]{1,32}$", options: .regularExpression) != nil { about["appVersion"] = v }
        return about
    }

    private enum ReportOutcome { case sent, unsupported, retry }

    /// A report about the app, not the person: sent without flushing queued events early.
    private func sendReport(_ path: String, _ body: [String: Any]) async -> ReportOutcome {
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        guard let url = URL(string: base + path), let data = try? JSONSerialization.data(withJSONObject: body) else { return .retry }
        var status = 0, reply = Data()
        if let exchanger = transport as? EngageExchanger {
            guard let answer = try? await exchanger.exchange(url, headers: headers, body: data) else { return .retry }
            (status, reply) = answer
        } else {
            guard let answer = try? await transport.post(url, headers: headers, body: data) else { return .retry }
            status = answer
        }
        // A refused body stays refused, so it counts as sent.
        if [200, 400, 413, 422].contains(status) { return .sent }
        if status == 404, !(String(data: reply, encoding: .utf8) ?? "").contains("unknown_install") { return .unsupported }
        return .retry
    }

    /// The App Inbox for this person, or nil when it cannot be read.
    public func inbox() async -> Inbox? {
        guard canCollect, let reader = transport as? EngageReader else { return nil }
        await flush(force: true)
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/v1/inbox?installId=" + installId) else { return nil }
        var headers = ["authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        guard let (status, data) = try? await reader.get(url, headers: headers), status == 200 else { return nil }
        return Inbox.parse(data)
    }

    /// Marks inbox messages read; the campaign counts them as read.
    @discardableResult
    public func markInboxRead(_ ids: [String]) async -> Bool { await inboxAction("/v1/inbox/read", ids) }

    /// Removes inbox messages for this person, on every device.
    @discardableResult
    public func removeFromInbox(_ ids: [String]) async -> Bool { await inboxAction("/v1/inbox/delete", ids) }

    private func inboxAction(_ path: String, _ ids: [String]) async -> Bool {
        guard canCollect, !ids.isEmpty else { return false }
        return (try? await post(path, ["installId": installId, "ids": Array(ids.prefix(100))])) == 200
    }

    /// Saves a crash synchronously so it survives the app dying. It is sent on the next launch.
    public nonisolated func recordCrash(type: String, message: String, stack: [String]) {
        guard !config.requireConsent || storage.get("consent") == "granted" else { return }
        var props = errorProps(type: type, message: message, stack: stack, fatal: true, trail: trail.describe(), source: "crash")
        props["at"] = ISO8601DateFormatter.engage.string(from: Date())
        storage.set("crash", Self.encode(props))
    }

    public var pending: Int { queue.count }

    private var screensSent: String?

    /// Tells FT.Engage which screens your app can open, so every button, push and link in the console can pick one
    /// from a list instead of a typed address. Use `:name` for a parameter, as in `/transfer/:id`. Safe to call on
    /// every launch: it sends once per launch, only when something changed, and stays quiet when offline.
    @discardableResult
    public func registerScreens(_ screens: [EngageScreen]) async -> Bool {
        let valid = Dictionary(screens.filter(\.valid).map { ($0.route, $0.name.trimmingCharacters(in: .whitespaces)) }, uniquingKeysWith: { _, last in last })
        guard !valid.isEmpty, valid.count <= 300 else { return false }
        let routes = valid.sorted { $0.key < $1.key }.map { ["route": $0.key, "name": $0.value] }
        let fingerprint = Self.encode(routes)
        if screensSent == fingerprint { return true }
        guard let status = try? await post("/v1/app/routes", ["routes": routes]), status == 200 else { return false }
        screensSent = fingerprint
        return true
    }

    private static func encode(_ value: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    private func active() -> String {
        let t = now()
        if sid == nil || t.timeIntervalSince(lastActivity) > config.sessionTimeout {
            if let old = sid { enqueue("session.ended", ["sid": old], at: lastActivity) }
            sid = Ids.session()
            inApp?.setSession(sid!)
            reportedInSession = 0
            reported.removeAll()
            lastActivity = t
            enqueue("session.started", ["sid": sid!])
            enqueue("app.opened", ["sid": sid!])
        }
        lastActivity = t
        return sid!
    }

    private var screenRules: ScreenRules

    /// Whether the project masks names and addresses more strictly. True until the server has said.
    public var strictMasking: Bool { screenRules.strict }

    /// Reads the project's masking setting, and keeps reading it. Called by whatever reads words off the screen.
    public func refreshScreenRules() async {
        screenRules.wanted = true
        guard canCollect, let reader = transport as? EngageReader, screenRules.claim(now()) else { return }
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        guard let (status, body) = try? await reader.get(URL(string: base + "/v1/sdk/settings")!, headers: headers) else { return }
        screenRules.answer(status, body, storage: storage)
    }

    /// False while consent is required and not granted. Nothing is queued or sent then.
    public var canCollect: Bool { !config.requireConsent || consent == "granted" }

    /// Records the person's answer. Denying clears everything waiting to be sent.
    public func setConsent(_ granted: Bool) async {
        consent = granted ? "granted" : "denied"
        storage.set("consent", consent)
        inApp?.setConsented(canCollect)
        if screenRules.wanted { await refreshScreenRules() }
        if granted {
            await flush(force: true)
            return
        }
        queue.removeAll()
        pendingIssues.removeAll()
        pendingIdentify = nil
        pendingLogout = false
        replay.restart()
        await uploader?.clear()
        for key in ["queue", "issues", "crash"] { storage.set(key, nil) }
    }

    /// Clears identity, queue, consent and registration, and starts again with a new install id.
    public func forget() async {
        inApp?.forget()
        replay.restart()
        await uploader?.clear()
        for key in ["queue", "issues", "user", "registered", "consent", "referrer", "crash", "integrity.at", "integrity.band", "consents", "install_source", "install_source.done"] { storage.set(key, nil) }
        pendingInstallSource = nil
        queue.removeAll()
        pendingIssues.removeAll()
        pendingIdentify = nil
        pendingLogout = false
        userId = nil
        consent = nil
        inApp?.setConsented(canCollect)
        slots = []
        for key in ["app_look", "slots.seen", "slots.report"] { storage.set(key, nil) }
        sid = nil
        trail.clear()
        struggle.forget()
        installId = Ids.install()
        storage.set("install", installId)
        forgetDeviceSecret(storage)
        deviceSecret = keptDeviceSecret(storage)
        pendingRegister = Self.registration(installId, config, storage)
    }

    private static func registration(_ id: String, _ config: EngageConfig, _ storage: EngageStorage) -> [String: Any] {
        var body: [String: Any] = ["installId": id, "platform": config.platform, "sdkVersion": ftEngageSdkVersion, "timezone": TimeZone.current.identifier]
        body["appVersion"] = config.appVersion
        if let appId = config.appId ?? Bundle.main.bundleIdentifier, appId.range(of: "^[A-Za-z0-9._-]{1,150}$", options: .regularExpression) != nil { body["appId"] = appId }
        if let data = storage.get("push")?.data(using: .utf8), let push = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            body["pushStatus"] = push["status"]
            if push["status"] == PushStatus.granted.rawValue { body["pushToken"] = push["token"] }
        }
        return body
    }

    /// Reports whether this device allows notifications and its push token (the Firebase Cloud Messaging
    /// registration token). Kept on the device and sent with every registration, so it is never lost. A call without
    /// a token keeps the one already stored, unless the status is `.denied`. The token is sent only while granted.
    public func setPush(_ status: PushStatus, token: String? = nil) async {
        var push = ["status": status.rawValue]
        if let token, (20...4096).contains(token.count) {
            push["token"] = token
        } else if status != .denied, let data = storage.get("push")?.data(using: .utf8),
                  let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] {
            push["token"] = saved["token"]
        }
        storage.set("push", Self.encode(push))
        pendingRegister = Self.registration(installId, config, storage)
        await flush(force: true)
    }

    /// Call with a notification's payload when it arrives while the app is open.
    public func pushReceived(_ payload: [AnyHashable: Any]) { reportPush("push.received", payload) }

    /// Call with a notification's payload when the person taps it, and the id of the button tapped, if any. Reported once
    /// per send. Returns where to go: the button's link or the campaign's deep link, if any.
    @discardableResult
    public func pushOpened(_ payload: [AnyHashable: Any], button: String? = nil) -> String? {
        reportPush("push.opened", payload, button: button)
        return pushTarget(payload, button: button)
    }

    private func reportPush(_ name: String, _ payload: [AnyHashable: Any], button: String? = nil) {
        guard let send = pushSend(payload) else { return }
        if name == "push.opened" {
            guard !openedSends.contains(send) else { return }
            openedSends.insert(send)
        }
        if let button, pushButtons(payload).contains(where: { $0.id == button }) {
            track(name, ["send": send, "button": button])
        } else {
            track(name, ["send": send])
        }
    }

    private func enqueue(_ name: String, _ props: [String: Any], at: Date? = nil, revenue: Revenue? = nil) {
        guard canCollect else { return }
        var event: [String: Any] = ["eventId": Ids.event(), "name": name, "installId": installId, "at": ISO8601DateFormatter.engage.string(from: at ?? now()), "props": props]
        event["userId"] = userId
        event["screen"] = screenName.map { String($0.prefix(128)) }
        event["revenue"] = revenue?.json
        inApp?.onEvent(name, screen: screenName)
        queue.append(event)
        if queue.count > config.maxQueue { queue.removeFirst(queue.count - config.maxQueue) }
        storage.set("queue", Self.encode(queue))
    }

    /// Called when the server refused the identity proof, with the reason. The app goes on sending anonymously; call
    /// `identify` again with a fresh `userHash`.
    private var identityRefused: (@Sendable (String) -> Void)?

    public func onIdentityRefused(_ handler: @escaping @Sendable (String) -> Void) {
        identityRefused = handler
    }

    /// Links this install to a person. When the project requires signed identity, pass the `userHash` your
    /// server made (and `userHashExpiresAt` for a hash that expires). `marketingConsent` records the person's
    /// choice per channel: email, whatsapp or sms.
    public func identify(
        _ userId: String, email: String? = nil, phone: String? = nil, traits: [String: Any] = [:],
        userHash: String? = nil, userHashExpiresAt: Int? = nil, marketingConsent: [String: Bool] = [:]
    ) async {
        self.userId = userId
        storage.set("user", userId)
        guard canCollect else { return }
        pendingLogout = false
        var body: [String: Any] = ["installId": installId, "userId": userId, "traits": traits]
        body["email"] = email
        body["phone"] = phone
        if let userHash, userHash.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil {
            body["userHash"] = userHash
            if let userHashExpiresAt, userHashExpiresAt >= 1, userHashExpiresAt <= 4_102_444_800 { body["userHashExpiresAt"] = userHashExpiresAt }
        }
        let channels = marketingConsent.filter { ["email", "whatsapp", "sms"].contains($0.key) }
        if !channels.isEmpty { body["consent"] = channels.mapValues { $0 ? "granted" : "denied" } }
        pendingIdentify = body
        await flush()
    }

    public func logout() async {
        userId = nil
        pendingIdentify = nil
        pendingLogout = true
        storage.set("user", nil)
        trail.clear()
        struggle.forget()
        await flush()
    }

    /// Records the choices a person made about how their data is used, such as `["analytics": true, "marketing_email":
    /// false]`, as consent receipts the Nigeria Data Protection Act asks you to keep. Returns each receipt with a link the
    /// person can open, or nil when offline; the choices are then kept and sent with the next flush.
    @discardableResult
    public func recordConsent(_ purposes: [String: Bool], language: String? = nil) async -> [[String: Any]]? {
        guard canCollect else { return nil }
        var body: [String: Any] = ["installId": installId, "purposes": purposes]
        body["userId"] = userId
        body["language"] = language
        await flush(force: true)
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret, "content-type": "application/json"]
        headers["x-engage-app"] = config.appId
        if let exchanger = transport as? EngageExchanger,
           let (status, data) = try? await exchanger.exchange(URL(string: base + "/v1/consent")!, headers: headers, body: JSONSerialization.data(withJSONObject: body)) {
            if status == 200 { return ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["receipts"] as? [[String: Any]]) ?? [] }
            if status == 400 { return [] }
        } else if (transport as? EngageExchanger) == nil, let status = try? await post("/v1/consent", body), [200, 400].contains(status) {
            return []
        }
        pendingConsents.append(body)
        if pendingConsents.count > 20 { pendingConsents.removeFirst(pendingConsents.count - 20) }
        storage.set("consents", Self.encode(pendingConsents))
        return nil
    }

    /// Reports a problem the person just ran into, such as a failed sign in. FT.Engage records it with this
    /// device and, when the person is known in your project, reaches them within a minute by push, in-app
    /// message or email. Pass what the person typed as `attemptedEmail` or `attemptedPhone`, never a password.
    /// Returns true once delivered; otherwise it is kept and sent with the next flush.
    @discardableResult
    public func reportIssue(
        _ kind: IssueKind, code: String? = nil, message: String? = nil, screen: String? = nil, httpStatus: Int? = nil,
        requestId: String? = nil, attemptedEmail: String? = nil, attemptedPhone: String? = nil, props: [String: Any] = [:]
    ) async throws -> Bool {
        guard canCollect else { return false }
        if kind == .paymentFailed { inApp?.paymentFailed() }
        let issue = try buildIssue(
            installId: installId, kind: kind, at: now(), code: code, message: message, screen: screen ?? screenName,
            httpStatus: httpStatus, requestId: requestId, attemptedEmail: attemptedEmail, attemptedPhone: attemptedPhone, props: props
        )
        let id = issue["issueId"] as! String
        pendingIssues.append(issue)
        if pendingIssues.count > 20 { pendingIssues.removeFirst(pendingIssues.count - 20) }
        storage.set("issues", Self.encode(pendingIssues))
        await flush(force: true)
        let delivered = !pendingIssues.contains { ($0["issueId"] as? String) == id }
        if delivered { await inApp?.refresh(force: true) }
        return delivered
    }

    /// Records an event. Pass `revenue` when the event earned money, such as `try Revenue(250000, "NGN")` for
    /// ₦2,500: the amount is in the smallest unit of the currency, and is kept apart from the properties. A `sku`
    /// property on the same event says what was bought.
    public func track(_ name: String, _ props: [String: Any] = [:], revenue: Revenue? = nil) {
        guard name.range(of: "^[a-z][a-z0-9_.]{0,63}$", options: .regularExpression) != nil else { return }
        _ = active()
        enqueue(name, props, revenue: revenue)
    }

    /// Says where a task of yours begins and ends, such as `taskStarted("renew_licence")`, so that FT.Engage can
    /// show where people stop in it. Name the task, never the person or what they typed.
    public func taskStarted(_ task: String) { self.task(task, "started") }

    public func taskFinished(_ task: String) { self.task(task, "finished") }

    public func taskFailed(_ task: String) { self.task(task, "failed") }

    private func task(_ task: String, _ state: String) {
        let name = String(task.trimmingCharacters(in: .whitespaces).prefix(48))
        if !name.isEmpty { track("ft.task", ["task": name, "state": state]) }
    }

    public func screen(_ name: String) {
        let clean = String(name.trimmingCharacters(in: .whitespaces).prefix(128))
        guard !clean.isEmpty, clean != screenName else { return }
        endZone()
        let session = active()
        let from = screenName
        screenName = clean
        inApp?.screenChanged(clean)
        fingerprint = nil
        contentOnScreen = 0
        shownErrors.removeAll()
        taps.removeAll()
        trail.add(clean)
        var props: [String: Any] = ["sid": session]
        props["from"] = from
        enqueue("screen.viewed", props)
        checkStruggle(here: false)
        struggle.enter(clean, at: now().timeIntervalSince1970)
        lastCode = nil
        framesThisVisit = 0
        lastHash = nil
        lastClean = nil
        if config.frames != nil, canCollect, !replayOff { _ = replay.add(["k": "screen", "name": clean], at: now()) }
    }

    /// Whether frames are being recorded: set in the config, consent given and replay allowed by the project.
    nonisolated var frameWidth: CGFloat? { config.frames?.width }

    public var recordingFrames: Bool { config.frames != nil && canCollect && !replayOff }

    /// The rules frames follow, or nil when replay is off.
    public nonisolated var frameConfig: FrameConfig? { config.frames }

    /// Marks the app going to the background or coming back, for replay.
    public func mark(_ kind: String) {
        guard recordingFrames, ["bg", "fg", "focus"].contains(kind) else { return }
        _ = replay.add(["k": kind], at: now())
    }

    private var zone: [Int]?
    private var zoneIdle: Task<Void, Never>?

    /// Whether a secret is being entered right now. No frame is taken meanwhile.
    public var entering: Bool { zone != nil }

    /// A touch where a secret is entered. Only the area is kept, once when entry starts and once when it ends.
    public func zoneTap(x: Int, y: Int, width: Int, height: Int) {
        guard screenName != nil else { return }
        _ = active()
        let next = [max(0, x), max(0, y), max(1, width), max(1, height)]
        if zone != next {
            endZone()
            zone = next
            taps.removeAll()
            trail.add("secure entry")
            addZone(next)
        }
        zoneIdle?.cancel()
        zoneIdle = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { await self?.endZone() }
        }
    }

    /// Ends secret entry, after a pause or on leaving the screen.
    public func endZone() {
        zoneIdle?.cancel()
        zoneIdle = nil
        guard let ended = zone else { return }
        zone = nil
        addZone(ended)
    }

    private func addZone(_ zone: [Int]) {
        guard recordingFrames else { return }
        _ = replay.add(["k": "zonetap", "zone": zone], at: now())
    }

    /// Where a finger went, in frame pixels, so replay can show the movement.
    public func touched(x: Int, y: Int, toX: Int? = nil, toY: Int? = nil, millis: Int = 0, dead: Bool = false) {
        guard recordingFrames else { return }
        var event: [String: Any] = ["k": "tap", "x": max(0, x), "y": max(0, y)]
        if let toX, let toY {
            event = ["k": "swipe", "x": max(0, x), "y": max(0, y), "x2": max(0, toX), "y2": max(0, toY), "d": min(60_000, max(1, millis))]
        } else if dead {
            event["dead"] = true
        }
        _ = replay.add(event, at: now())
    }

    /// Records a masked frame the platform layer took. Error frames, and the clean frame just before them, are sent at once.
    public func frameTaken(_ shot: CapturedFrame, why: FrameReason, error: String? = nil) async {
        guard let config = config.frames, let uploader, recordingFrames, !entering else { return }
        let urgent = why == .error
        let t = now()
        if !urgent {
            guard framesThisVisit < config.maxPerVisit, t.timeIntervalSince(lastFrameAt) >= config.minGap else { return }
            if let lastHash, hashDistance(lastHash, shot.hash) <= 2 { return }
        }
        let id = newFrameId()
        var event: [String: Any] = ["k": "frame", "id": id, "w": shot.width, "h": shot.height,
                                    "why": (framesThisVisit == 0 && !urgent ? FrameReason.screen : why).rawValue,
                                    "mv": maskingVersion, "pl": config.level.rawValue, "ph": shot.hash, "kind": "image"]
        if !shot.masks.isEmpty { event["masks"] = shot.masks.prefix(100).map(\.wire) }
        if urgent, let error, !error.isEmpty { event["err"] = String(error.prefix(120)) }
        guard replay.add(event, at: t) else { return }
        framesThisVisit += 1
        lastFrameAt = t
        lastHash = shot.hash
        let body: [String: Any] = ["installId": installId, "sid": replay.sid, "id": id, "mime": shot.mime,
                                   "data": shot.bytes.base64EncodedString(), "w": shot.width, "h": shot.height, "mv": maskingVersion]
        if urgent, let before = lastClean { await uploader.sendNow(before) }
        if !urgent { lastClean = id }
        await uploader.add(id, body, urgent: urgent)
        if urgent { await flush(force: true) }
    }

    private func postStatus(_ path: String, _ body: Any) async -> Int? {
        try? await post(path, body)
    }

    @discardableResult
    public func content(_ content: ScreenContent) -> ContentChange {
        guard screenName != nil, !entering else { return .none }
        Task { await refreshScreenRules() }
        guard screenRules.known else { return .none }
        let n = content.normalised(strict: screenRules.strict)
        guard !n.empty, n.fingerprint != fingerprint, contentOnScreen < 30 else { return .none }
        fingerprint = n.fingerprint
        contentOnScreen += 1
        let session = active()
        let at = now().timeIntervalSince1970
        var changed = n.props.merging(["sid": session]) { $1 }
        if let names = ai?.names {
            for k in ["title", "texts", "buttons", "fields", "errors", "dialog"] { if let v = changed[k] as? String { changed[k] = maskNames(names, v) } }
        }
        if let screens = ai?.screens {
            let text = ["title", "fields", "buttons", "texts", "errors"].compactMap { changed[$0] as? String }.joined(separator: " | ")
            let kind = screens.predict(text)
            if struggle.kind == nil || kind.label != "other" { struggle.kind = kind.label }
            changed["ai_kind"] = kind.label
            changed["ai_v"] = screens.tag
        }
        enqueue("screen.changed", changed)
        var newError: String?
        for e in n.errors {
            let key = "\(e.placement)|\(e.field ?? "")|\(e.message)"
            guard shownErrors.insert(key).inserted else { continue }
            let message = ai?.names.map { maskNames($0, e.message) } ?? e.message
            trail.add("saw \(message)")
            var props: [String: Any] = ["sid": session, "where": e.placement, "message": message]
            props["field"] = e.field.map { field in ai?.names.map { maskNames($0, field) } ?? field }
            if let errors = ai?.errors {
                let code = errors.predict(e.message).label
                lastCode = code
                props["ai_code"] = code
                props["ai_v"] = errors.tag
                props["ai_kind"] = struggle.kind
            }
            enqueue("ui.error_shown", props)
            struggle.error(e.message, at: at)
            newError = newError ?? message
        }
        if newError == nil { struggle.changed(at: at) }
        checkStruggle(here: true)
        return newError.map(ContentChange.error) ?? .changed
    }

    private func withoutNames(_ text: String) -> String {
        let hidden = hideNames(text)
        return ai?.names.map { maskNames($0, hidden) } ?? hidden
    }

    public func tap(x: Double, y: Double, label: String? = nil, dead: Bool = false, width: Double? = nil, height: Double? = nil) {
        guard screenName != nil else { return }
        let session = active()
        let cx = (min(1, max(0, x)) * 1000).rounded() / 1000
        let cy = (min(1, max(0, y)) * 1000).rounded() / 1000
        let clean = label.flatMap { keyLabel($0) ? nil : shownText($0, strict: screenRules.strict, max: 32, names: withoutNames) }
        trail.add(clean.map { "tap \($0)" } ?? "tap")
        var props: [String: Any] = ["sid": session, "x": cx, "y": cy]
        if let width, let height, width > 0, height > 0 {
            props["vw"] = Int(width.rounded())
            props["vh"] = Int(height.rounded())
        }
        props["label"] = clean
        if dead { props["dead"] = true }
        enqueue("ui.tap", props)
        guard let burst = rageBurst(cx, cy, at: now(), width: width, height: height) else { return }
        if recordingFrames { replay.markRage() }
        enqueue("ui.rage_tap", props.merging(["taps": burst]) { $1 })
    }

    /// Three taps within a second and 48 points of the latest one, reported once until the taps pause. Without a size the reach is a share of the screen.
    private func rageBurst(_ x: Double, _ y: Double, at: Date, width: Double?, height: Double?) -> Int? {
        taps = taps.filter { at.timeIntervalSince($0.at) <= 1 }
        if taps.isEmpty { raging = false }
        taps.append((x, y, at))
        let sized = (width ?? 0) > 0 && (height ?? 0) > 0
        let w = sized ? width! : 1
        let h = sized ? height! : 1
        let reach = sized ? 48 : 0.06
        let near = taps.filter { hypot(($0.x - x) * w, ($0.y - y) * h) <= reach }.count
        guard near >= 3, !raging else { return nil }
        raging = true
        return near
    }

    public func error(type: String, message: String, stack: [String] = Thread.callStackSymbols, fatal: Bool = false, source: String = "app") {
        let props = errorProps(type: type, message: message, stack: stack, fatal: fatal, trail: trail.describe(), source: source)
        let signature = props["signature"] as! String
        let t = now()
        if let last = reported[signature], t.timeIntervalSince(last) < 60 { return }
        guard reportedInSession < 25 else { return }
        reported[signature] = t
        reportedInSession += 1
        let session = active()
        enqueue("app.error", props.merging(["sid": session]) { $1 })
    }

    public func error(_ error: Error, fatal: Bool = false) {
        self.error(type: String(describing: Swift.type(of: error)), message: String(describing: error), fatal: fatal)
    }

    public func opened(from url: URL) async {
        guard canCollect, let found = readLink(url) else { return }
        track("link.opened", ["url_host": found.host ?? NSNull(), "source": found.source ?? NSNull(), "medium": found.medium ?? NSNull(), "campaign": found.campaign ?? NSNull(), "click_id_type": found.clickIdType ?? NSNull()])
        if let referrer = found.referrer, storage.get("referrer") == nil {
            storage.set("referrer", referrer)
            _ = try? await post("/v1/attribution/install", ["installId": installId, "referrer": referrer])
        }
    }

    /// True until this install has reported where it came from, so the app only asks Apple once.
    public var needsInstallSource: Bool { storage.get("install_source.done") == nil && pendingInstallSource == nil }

    /// Reports an Apple Search Ads token, or a referrer, once per install. It waits for the install to be registered
    /// and is kept until the server has answered, so a launch without network is not lost.
    public func reportInstallSource(referrer: String? = nil, appleToken: String? = nil, probable: Bool = false, osVersion: String? = nil) async {
        guard canCollect, needsInstallSource else { return }
        let r = referrer?.trimmingCharacters(in: .whitespaces).prefix(1000)
        let a = appleToken?.trimmingCharacters(in: .whitespaces).prefix(4096)
        var body: [String: Any] = [:]
        if let r, !r.isEmpty { body["referrer"] = String(r) }
        if let a, !a.isEmpty { body["appleToken"] = String(a) }
        if probable {
            body["probable"] = true
            if let v = osVersion?.trimmingCharacters(in: .whitespaces).prefix(32), !v.isEmpty { body["osVersion"] = String(v) }
        }
        guard !body.isEmpty else { return }
        pendingInstallSource = body
        storage.set("install_source", Self.encode(body))
        await flush()
    }

    /// Asks AdServices for this install's Apple Search Ads token and reports it. Does nothing where AdServices is missing.
    public func reportAppleSearchAds() async {
        guard canCollect, needsInstallSource else { return }
        if let token = AppleSearchAds.token() {
            await reportInstallSource(appleToken: token)
            return
        }
        guard config.probableMatching, storage.get("registered") == nil, storage.get("probable.tried") == nil else { return }
        storage.set("probable.tried", "1")
        await reportInstallSource(probable: true, osVersion: Self.osVersion())
    }

    /// Apple can take a little while to know about an install, and the answer to that is in a body the transport does
    /// not read, so a token is sent up to 3 times at least 30 seconds apart. The server ignores repeats once attributed.
    private func sendInstallSource() async {
        guard let body = pendingInstallSource, storage.get("registered") != nil else { return }
        if let next = body["next"] as? Double, now().timeIntervalSince1970 < next { return }
        var payload = body
        payload["tries"] = nil
        payload["next"] = nil
        payload["installId"] = installId
        guard let (status, reply) = await installSourceExchange(payload), status == 200 || status == 400 else { return }
        if status == 200 { await deliverDeferred(reply) }
        let tries = ((body["tries"] as? Int) ?? 0) + 1
        if status == 200, body["appleToken"] != nil, tries < 3 {
            var again = body
            again["tries"] = tries
            again["next"] = now().timeIntervalSince1970 + 30
            pendingInstallSource = again
            storage.set("install_source", Self.encode(again))
        } else {
            pendingInstallSource = nil
            storage.set("install_source", nil)
            storage.set("install_source.done", "1")
        }
    }

    func post(_ path: String, _ body: Any) async throws -> Int {
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        return try await transport.post(URL(string: base + path)!, headers: headers, body: try JSONSerialization.data(withJSONObject: body))
    }

    /// Sends a replay chunk and reads the project's replay switches from the reply.
    private func postReplay(_ chunk: [String: Any]) async throws -> Int {
        guard let exchanger = transport as? EngageExchanger else { return try await post("/v1/replay", chunk) }
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        let (status, data) = try await exchanger.exchange(URL(string: base + "/v1/replay")!, headers: headers, body: try JSONSerialization.data(withJSONObject: chunk))
        if status == 200 { showAmounts = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["showAmounts"] as? Bool == true }
        return status
    }

    /// Drops a refused identify so it cannot hold back everything queued after it.
    private func refuseIdentity(_ refused: [String: Any], _ reason: String) {
        guard Self.same(pendingIdentify, refused) else { return }
        pendingIdentify = nil
        userId = nil
        storage.set("user", nil)
        identityRefused?(reason)
    }

    private func sendIdentify(_ identify: [String: Any]) async -> Bool {
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        var status: Int?
        if let exchanger = transport as? EngageExchanger, let data = try? JSONSerialization.data(withJSONObject: identify),
           let (code, reply) = try? await exchanger.exchange(URL(string: base + "/v1/identify")!, headers: headers, body: data) {
            status = code
            let error = ((try? JSONSerialization.jsonObject(with: reply)) as? [String: Any])?["error"] as? String
            if code == 401, let error, error.hasPrefix("identity_") {
                refuseIdentity(identify, error)
                return true
            }
        } else if !(transport is EngageExchanger) {
            status = try? await post("/v1/identify", identify)
        }
        guard status == 200 || status == 400 else {
            backOff()
            return false
        }
        if Self.same(pendingIdentify, identify) { pendingIdentify = nil }
        return true
    }

    private func step(_ path: String, _ body: Any, _ ok: Set<Int>) async -> Bool {
        if let status = try? await post(path, body), ok.contains(status) { return true }
        backOff()
        return false
    }

    private func backOff() {
        failures += 1
        retryAt = now().addingTimeInterval(Double(min(300, 1 << min(failures, 9))))
    }

    /// True when `current` is still the value that was sent, so a change made while it was in flight is kept.
    private static func same(_ current: [String: Any]?, _ sent: [String: Any]) -> Bool {
        current.map { encode($0) == encode(sent) } ?? false
    }

    /// One flush as persisted GraphQL Sync requests: true when everything was sent, false when it stopped and should
    /// wait for the retry, nil when the server or transport has no Sync, so the REST calls run instead.
    private func syncNow() async -> Bool? {
        guard let exchanger = transport as? EngageExchanger else { return nil }
        var base = config.endpoint.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var headers = ["content-type": "application/json", "authorization": "Bearer \(config.publicKey)", deviceSecretHeader: deviceSecret]
        headers["x-engage-app"] = config.appId
        for _ in 0..<20 {
            let register = pendingRegister
            let logout = pendingLogout
            let identify = pendingIdentify
            let consents = Array(pendingConsents.prefix(20))
            let issues = Array(pendingIssues.prefix(10))
            let batch = Array(queue.prefix(50))
            if register == nil, !logout, identify == nil, consents.isEmpty, issues.isEmpty, batch.isEmpty { return true }
            var input: [String: Any] = ["installId": installId]
            if let register { input["register"] = register }
            if logout { input["logout"] = true }
            if let identify { input["identify"] = identify }
            if !consents.isEmpty { input["consents"] = consents }
            if !issues.isEmpty { input["issues"] = issues }
            if !batch.isEmpty { input["events"] = ["sentAt": ISO8601DateFormatter.engage.string(from: now()), "events": batch] }
            let request: [String: Any] = ["id": "Sync.v1", "variables": ["input": input]]
            guard let data = try? JSONSerialization.data(withJSONObject: request),
                  let (status, reply) = try? await exchanger.exchange(URL(string: base + "/v1/graphql")!, headers: headers, body: data)
            else {
                backOff()
                return false
            }
            if status == 404 { return nil }
            if status >= 500 || [429, 401, 403].contains(status) {
                backOff()
                return false
            }
            let parsed = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any]
            let sync = (parsed?["data"] as? [String: Any])?["sync"] as? [String: Any]
            guard status == 200, let done = sync?["done"] as? [String: Any], let doneConsents = done["consents"] as? Int else {
                if status == 200 || status == 400 { return nil }
                backOff()
                return false
            }
            if done["register"] as? Bool == true, let register {
                storage.set("registered", Self.encode(register))
                if Self.same(pendingRegister, register) { pendingRegister = nil }
            }
            if done["logout"] as? Bool == true, logout { pendingLogout = false }
            let stopped = sync?["stopped"] as? [String: Any]
            let stoppedAtIdentify = stopped?["step"] as? String == "identify" && stopped?["status"] as? Int == 401
            if let identify, let refused = done["identifyError"] as? String ?? (stoppedAtIdentify ? "identity_unverified" : nil) {
                refuseIdentity(identify, refused)
            } else if done["identify"] as? Bool == true, let identify, Self.same(pendingIdentify, identify) {
                pendingIdentify = nil
            }
            if doneConsents > 0 {
                pendingConsents.removeFirst(min(doneConsents, consents.count, pendingConsents.count))
                storage.set("consents", Self.encode(pendingConsents))
            }
            if let doneIssues = done["issues"] as? Int, doneIssues > 0 {
                pendingIssues.removeFirst(min(doneIssues, issues.count, pendingIssues.count))
                storage.set("issues", Self.encode(pendingIssues))
            }
            if done["events"] as? Bool == true {
                queue.removeFirst(min(batch.count, queue.count))
                storage.set("queue", Self.encode(queue))
            }
            if stopped != nil, !stoppedAtIdentify {
                backOff()
                return false
            }
        }
        return true
    }

    public func flush(force: Bool = false) async {
        guard canCollect else { return }
        if screenRules.wanted { await refreshScreenRules() }
        guard force || now() >= retryAt else { return }
        if config.sync, !syncOff {
            switch await syncNow() {
            case .some(false): return
            case .none: syncOff = true
            case .some(true): break
            }
        }
        if let r = pendingRegister {
            guard await step("/v1/register", r, [200, 400]) else { return }
            storage.set("registered", Self.encode(r))
            if Self.same(pendingRegister, r) { pendingRegister = nil }
        }
        await sendInstallSource()
        await sendPendingLink()
        if pendingLogout {
            guard await step("/v1/logout", ["installId": installId], [200, 400, 404]) else { return }
            pendingLogout = false
        }
        if let i = pendingIdentify {
            guard await sendIdentify(i) else { return }
        }
        while let consent = pendingConsents.first {
            guard await step("/v1/consent", consent, [200, 400, 404]) else { return }
            pendingConsents.removeFirst()
            storage.set("consents", Self.encode(pendingConsents))
        }
        while let issue = pendingIssues.first {
            guard await step("/v1/issues", issue, [200, 201, 400, 404]) else { return }
            pendingIssues.removeFirst()
            storage.set("issues", Self.encode(pendingIssues))
        }
        while recordingFrames, let chunk = replay.take(installId: installId, platform: config.platform) {
            let status = try? await postReplay(chunk)
            if status == 403 {
                replayOff = true
                await uploader?.clear()
                break
            }
            guard let status, status < 500, status != 429 else { return }
        }
        await uploader?.pump()
        while !queue.isEmpty {
            let batch = Array(queue.prefix(50))
            guard await step("/v1/events", ["sentAt": ISO8601DateFormatter.engage.string(from: now()), "events": batch], [200, 400, 422]) else { return }
            queue.removeFirst(batch.count)
            storage.set("queue", Self.encode(queue))
        }
        failures = 0
        retryAt = .distantPast
    }
}

extension ISO8601DateFormatter {
    nonisolated(unsafe) static let engage: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}
