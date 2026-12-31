import CryptoKit
import XCTest
@testable import FtEngage

private let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../contracts/fixtures/edge_ai")
private func text(_ name: String) -> String { try! String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) }
private func json(_ name: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(text(name).utf8)) as! [String: Any] }
private func hex(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }

final class ServingModels: EngageTransport, EngageReader, @unchecked Sendable {
    var files: [String: String] = [:]
    var manifest = ""
    var status = 200
    var downloads = 0
    var sent: [(path: String, body: [String: Any])] = []
    init(breakNames: Bool = false) {
        var models: [[String: Any]] = []
        for name in ["error-meaning", "screen-kind", "person-name", "struggle"] {
            files[name] = text("\(name).json")
            models.append(["name": name, "version": 1, "sha256": breakNames && name == "person-name" ? String(repeating: "0", count: 64) : hex(files[name]!)])
        }
        let doc: [String: Any] = ["models": models, "help": ["network": ["title": "Offline?", "body": "Try again on Wi-Fi."]]]
        manifest = String(data: try! JSONSerialization.data(withJSONObject: doc), encoding: .utf8)!
    }
    func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
        sent.append((url.path, (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]))
        return 200
    }
    func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
        if url.path == "/v1/models" { return (status, Data((status == 200 ? manifest : "").utf8)) }
        let parts = url.path.split(separator: "/")
        downloads += 1
        return (200, Data((files[String(parts[2])] ?? "").utf8))
    }
    var events: [[String: Any]] { sent.filter { $0.path == "/v1/events" }.flatMap { ($0.body["events"] as? [[String: Any]]) ?? [] } }
}

final class EdgeAITests: XCTestCase {
    func testFeaturesMatchTheSharedVectors() {
        let fixture = json("features.json")
        let size = fixture["buckets"] as! Int
        for case let v as [String: Any] in fixture["vectors"] as! [Any] {
            let t = v["text"] as! String
            XCTAssertEqual(EdgeText.normalise(t), v["normalised"] as? String, t)
            XCTAssertEqual(EdgeText.features(t), v["features"] as? [String], t)
            XCTAssertEqual(EdgeText.buckets(t, size: size), v["buckets"] as? [Int], t)
        }
    }

    func testModelsGiveTheSharedLabels() throws {
        for name in ["error-meaning", "screen-kind", "person-name"] {
            let model = try TextModel(json: json("\(name).json"))
            for case let c as [String: Any] in json("\(name).cases.json")["cases"] as! [Any] {
                let p = model.predict(c["text"] as! String)
                XCTAssertEqual(p.label, c["label"] as? String, c["text"] as! String)
                XCTAssertEqual(p.confidence, (c["confidence"] as! NSNumber).doubleValue, accuracy: 1e-4)
            }
        }
        let struggle = try StruggleModel(json: json("struggle.json"))
        for case let c as [String: Any] in json("struggle.cases.json")["cases"] as! [Any] {
            let f = (c["features"] as! [String: NSNumber]).mapValues(\.doubleValue)
            XCTAssertEqual(struggle.score(f), (c["score"] as! NSNumber).doubleValue, accuracy: 1e-4)
        }
    }

    func testNamesAreMaskedInRunsOrAfterAGreeting() throws {
        let names = try TextModel(json: json("person-name.json"))
        XCTAssertEqual(maskNames(names, "Hi Chiamaka, welcome back"), "Hi ••••••••, welcome back")
        XCTAssertEqual(maskNames(names, "Paid to Adeyemi Okonkwo today"), "Paid to ••••••• ••••••• today")
        XCTAssertEqual(maskNames(names, "Transfer Balance Settings"), "Transfer Balance Settings")
    }

    func testModelsAreCheckedKeptOfflineAndRemovedWhenTurnedOff() async throws {
        let t = ServingModels(breakNames: true)
        let storage = MemoryStorage()
        let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: storage, transport: t)
        let first = await engage.loadAi()
        XCTAssertNotNil(first?.errors)
        XCTAssertNil(first?.names, "a file failing its check is never used")
        XCTAssertEqual(first?.help["network"]?.title, "Offline?")
        let before = t.downloads
        t.status = 500
        let offline = await engage.loadAi()
        XCTAssertEqual(offline?.errors?.predict("No internet connection").label, "network")
        XCTAssertEqual(t.downloads, before + 1)
        t.status = 403
        let off = await engage.loadAi()
        XCTAssertNil(off)
        XCTAssertTrue(storage.values.keys.filter { $0.hasPrefix("ai.") }.isEmpty)
    }

    func testLabelsNamesAndHelpOnTheDevice() async throws {
        let t = ServingModels()
        let clock = Clock()
        var config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!)
        config.ai = false
        let storage = MemoryStorage()
        storage.set("screen.strict", "off")
        let engage = try FtEngage(config: config, storage: storage, transport: t, now: { clock.date })
        _ = await engage.loadAi()
        let shown = Shown()
        _ = engage.inApp?.subscribe { m in shown.add(m.title) }
        await engage.screen("LoginPage")
        await engage.content(ScreenContent(title: "Welcome back Chiamaka Okonkwo", buttons: ["Sign in", "Forgot password?"], fields: [ScreenField(label: "Email address", filled: true), ScreenField(label: "Password", filled: true)]))
        for (wait, placement, message) in [(20.0, "banner", "Incorrect email or password"), (60, "field", "Your password no correct"), (90, "dialog", "Incorrect email or password")] {
            clock.date = clock.date.addingTimeInterval(wait)
            await engage.content(ScreenContent(title: "Welcome back Chiamaka Okonkwo", buttons: ["Sign in"], errors: [ScreenError(placement: placement, message: message)]))
        }
        await engage.flush(force: true)
        let changed = t.events.first { $0["name"] as? String == "screen.changed" }?["props"] as? [String: Any]
        XCTAssertEqual(changed?["ai_kind"] as? String, "sign_in")
        let all = String(data: try JSONSerialization.data(withJSONObject: t.events), encoding: .utf8)!
        XCTAssertFalse(all.contains("Chiamaka"))
        let codes = t.events.filter { $0["name"] as? String == "ui.error_shown" }.compactMap { ($0["props"] as? [String: Any])?["ai_code"] as? String }
        XCTAssertEqual(codes, ["wrong_credentials", "wrong_credentials", "wrong_credentials"])
        let struggle = t.events.filter { $0["name"] as? String == "ui.struggle" }
        XCTAssertEqual(struggle.count, 1)
        XCTAssertGreaterThanOrEqual((struggle.first?["props"] as? [String: Any])?["score"] as? Double ?? 0, 0.7)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(shown.titles, ["Trouble signing in?"])
    }
}

final class NamesWithoutEdgeAITests: XCTestCase {
    func testNamesAreMaskedWithEdgeAiOff() async throws {
        let t = ServingModels()
        var config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!)
        config.ai = false
        let storage = MemoryStorage()
        storage.set("screen.strict", "off")
        let engage = try FtEngage(config: config, storage: storage, transport: t)
        await engage.screen("Transfer")
        await engage.content(ScreenContent(
            title: "Welcome back Chiamaka Okonkwo",
            texts: ["Paid to Adeyemi Balogun"],
            buttons: ["Send to Chiamaka Okonkwo", "Send Money"],
            fields: [ScreenField(label: "Note for Adeyemi Balogun", filled: false)],
            errors: [ScreenError(placement: "field", message: "Chiamaka Okonkwo cannot receive this", field: "Adeyemi Balogun")],
            dialog: "Pay Adeyemi Okonkwo"))
        await engage.tap(x: 0.5, y: 0.5, label: "Chiamaka Okonkwo")
        await engage.flush(force: true)
        let all = String(data: try JSONSerialization.data(withJSONObject: t.events), encoding: .utf8)! + (engage.trail.describe() ?? "")
        for name in ["Chiamaka", "Okonkwo", "Adeyemi", "Balogun"] { XCTAssertFalse(all.contains(name), name) }
        let changed = t.events.first { $0["name"] as? String == "screen.changed" }?["props"] as? [String: Any]
        XCTAssertEqual(changed?["buttons"] as? String, "Send to •••••••• ••••••• | Send Money")
    }

    func testTheLibraryCarriesTheSharedNameModel() throws {
        let names = try TextModel(json: json("person-name.json"))
        let bundled = try XCTUnwrap(bundledNames)
        for text in ["Chiamaka", "Okonkwo", "Balance", "Nwankwo"] { XCTAssertEqual(bundled.predict(text).label, names.predict(text).label) }
    }
}

final class Shown: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ t: String) { lock.withLock { items.append(t) } }
    var titles: [String] { lock.withLock { items } }
}

struct ScriptedModel: OnDeviceModel {
    let reply: @Sendable () async throws -> String?
    let asked: Asked
    func answer(instructions: String, prompt: String) async throws -> String? {
        asked.add(instructions)
        asked.add(prompt)
        return try await reply()
    }
}

final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}

final class HelpAgentTests: XCTestCase {
    func testSharedPromptAndAnswerRules() {
        let fixture = json("help_agent.json")
        XCTAssertEqual(helpInstructions, fixture["instructions"] as? String)
        XCTAssertEqual(codeWords, fixture["codeWords"] as? [String: String])
        for case let c as [String: Any] in fixture["prompts"] as! [Any] {
            let h = c["help"] as! [String: String]
            XCTAssertEqual(helpPrompt(c["message"] as! String, c["code"] as! String, HelpText(title: h["title"]!, body: h["body"]!)), c["prompt"] as? String)
        }
        for case let c as [String: Any] in fixture["answers"] as! [Any] {
            XCTAssertEqual(cleanAnswer(c["text"] as? String), c["clean"] as? String, c["text"] as! String)
        }
    }

    func testAsksWithMaskedTextAndFallsBack() async throws {
        var models = EdgeModels()
        models.errors = try TextModel(json: json("error-meaning.json"))
        models.names = try TextModel(json: json("person-name.json"))
        models.help["wrong_credentials"] = HelpText(title: "Forgot your PIN?", body: "Tap Forgot PIN to reset it.")
        let asked = Asked()
        let written = await explainError("Hi Chiamaka, your PIN no correct", models: models, model: ScriptedModel(reply: { " Your PIN was not accepted.  Tap Forgot PIN. " }, asked: asked))
        XCTAssertEqual(written, Explanation(code: "wrong_credentials", title: "Forgot your PIN?", answer: "Your PIN was not accepted. Tap Forgot PIN.", source: "device_model"))
        XCTAssertFalse(asked.all[1].contains("Chiamaka"))
        let leaky = await explainError("Your PIN no correct", models: models, model: ScriptedModel(reply: { "Your PIN 1234 is wrong" }, asked: Asked()))
        XCTAssertEqual(leaky.source, "prepared")
        let slow = await explainError("Your PIN no correct", models: models, model: ScriptedModel(reply: { try await Task.sleep(nanoseconds: 2_000_000_000); return "late" }, asked: Asked()), timeout: 0.05)
        XCTAssertEqual(slow.answer, "Tap Forgot PIN to reset it.")
        let none = await explainError("Something went wrong", models: nil, model: nil)
        XCTAssertEqual([none.code, none.source], ["unknown", "prepared"])
    }
}

final class AppleModelLiveTests: XCTestCase {
    func testAppleModelAnswersWhenTheDeviceHasIt() async throws {
        guard let model = AppleModel.available else { throw XCTSkip("no on-device model here") }
        var models = EdgeModels()
        models.errors = try TextModel(json: json("error-meaning.json"))
        let written = await explainError("Your password no correct", models: models, model: model, timeout: 60)
        print("APPLE MODEL:", written.source, written.answer)
        XCTAssertEqual(written.code, "wrong_credentials")
    }
}

final class CrashNamesTests: XCTestCase {
    func testNamesInAnErrorMessageDoNotLeaveWithTheCrashReport() {
        let props = errorProps(type: "Failure", message: "No wallet for Chiamaka Okonkwo", stack: [], fatal: false, trail: nil, source: "app")
        XCTAssertFalse("\(props["message"] ?? "")".contains("Okonkwo"))
    }
}
