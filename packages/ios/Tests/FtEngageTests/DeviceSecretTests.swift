import XCTest
@testable import FtEngage

final class DeviceSecretTests: XCTestCase {
    final class Recorder: EngageTransport, EngageReader, @unchecked Sendable {
        var sent: [[String: String]] = []
        func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 200 }
        func get(_ url: URL, headers: [String: String]) async throws -> (Int, Data) {
            sent.append(headers)
            return (200, Data("{}".utf8))
        }
    }

    func testOneDeviceKeepsOneSecretSendsItAndForgetsItWithItsId() async throws {
        let store = MemoryStorage()
        let t = Recorder()
        let config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!)
        let engage = try FtEngage(config: config, storage: store, transport: t)
        let kept = await engage.deviceSecret
        XCTAssertEqual(kept.count, 64)
        XCTAssertEqual(storedDeviceSecret(store), kept)
        _ = await engage.supportChat()
        XCTAssertEqual(t.sent.last?["x-engage-device-secret"], kept)
        await engage.forget()
        let next = await engage.deviceSecret
        XCTAssertNotEqual(next, kept)
    }
}
