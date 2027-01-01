import XCTest
@testable import FtEngage

final class FrameTests: XCTestCase {
    final class Flag: @unchecked Sendable { var wifi = false }

    private func make(_ t: FakeTransport, _ flag: Flag, budget: Int = 2 * 1024 * 1024) throws -> FtEngage {
        var config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!)
        config.frames = FrameConfig(minGap: 0, dailyBytes: budget, everythingOnMobileData: false)
        return try FtEngage(config: config, storage: MemoryStorage(), transport: t, now: { Date() }, unmetered: { flag.wifi })
    }

    private func shot(_ hash: String, bytes: Int = 300) -> CapturedFrame {
        CapturedFrame(bytes: Data(repeating: 7, count: bytes), mime: "image/jpeg", width: 360, height: 780, hash: hash)
    }

    func testTheThirdQuickTapInOnePlaceIsMarkedAsRageInReplayOnce() async throws {
        let t = FakeTransport()
        let engage = try make(t, Flag())
        await engage.screen("Pay")
        for (x, y) in [(100, 100), (100, 200), (100, 300), (200, 600), (230, 600), (200, 630), (200, 600)] {
            await engage.touched(x: x, y: y)
            await engage.tap(x: Double(x) / 390, y: Double(y) / 844, width: 390, height: 844)
        }
        await engage.flush()
        let events = t.sent.filter { $0.path == "/v1/replay" }.flatMap { $0.body["events"] as? [[String: Any]] ?? [] }
        XCTAssertEqual(events.filter { $0["k"] as? String == "tap" }.map { $0["rage"] as? Bool ?? false }, [false, false, false, false, false, true, false])
    }

    func testHashesAndIds() {
        XCTAssertEqual(averageHash(Array(repeating: 10, count: 32) + Array(repeating: 200, count: 32)), "00000000ffffffff")
        XCTAssertEqual(hashDistance("00000000ffffffff", "00000000fffffffe"), 1)
        XCTAssertNotNil(newFrameId().range(of: "^f[0-9a-f]{16}$", options: .regularExpression))
        XCTAssertNotNil(newReplaySid().range(of: "^s[0-9a-f]{8}$", options: .regularExpression))
    }

    func testErrorFramesGoAtOnceAndTheCleanFrameBeforeThemToo() async throws {
        let t = FakeTransport()
        let flag = Flag()
        let engage = try make(t, flag)
        await engage.screen("SignIn")
        await engage.frameTaken(shot("00000000ffffffff"), why: .screen)
        XCTAssertTrue(t.sent.filter { $0.path == "/v1/replay/frames" }.isEmpty, "waits for Wi-Fi")
        await engage.frameTaken(shot("ffffffff00000000"), why: .error, error: "Incorrect email or password")
        let frames = t.sent.filter { $0.path == "/v1/replay/frames" }
        XCTAssertEqual(frames.count, 2, "the error frame and the clean one before it")
        let chunk = try XCTUnwrap(t.sent.first { $0.path == "/v1/replay" }?.body)
        let events = try XCTUnwrap(chunk["events"] as? [[String: Any]])
        XCTAssertEqual(events.map { $0["k"] as? String }, ["screen", "frame", "frame"])
        XCTAssertEqual(events[2]["why"] as? String, "error")
        XCTAssertEqual(events[2]["err"] as? String, "Incorrect email or password")
        XCTAssertEqual(chunk["platform"] as? String, "ios")
        XCTAssertNotNil((chunk["sid"] as? String)?.range(of: "^s[0-9a-f]{8}$", options: .regularExpression))
    }

    func testOnWifiFramesFlowNearDuplicatesAreSkippedAndTheBudgetHolds() async throws {
        let t = FakeTransport()
        let flag = Flag()
        flag.wifi = true
        let engage = try make(t, flag, budget: 500)
        await engage.screen("Home")
        await engage.frameTaken(shot("00000000ffffffff"), why: .screen)
        await engage.frameTaken(shot("00000000fffffffe"), why: .change)
        await engage.frameTaken(shot("ffff0000ffff0000"), why: .change)
        XCTAssertEqual(t.sent.filter { $0.path == "/v1/replay/frames" }.count, 1, "a near duplicate is skipped and the daily budget stops the third")
    }

    func testReplayTurnedOffByTheProjectStopsEverything() async throws {
        final class ReplayOff: EngageTransport, @unchecked Sendable {
            var paths: [String] = []
            func post(_ url: URL, headers: [String: String], body: Data) async throws -> Int {
                paths.append(url.path)
                return url.path.hasPrefix("/v1/replay") ? 403 : 200
            }
        }
        let t = ReplayOff()
        let flag = Flag()
        flag.wifi = true
        var config = EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!)
        config.frames = FrameConfig(minGap: 0, everythingOnMobileData: false)
        let engage = try FtEngage(config: config, storage: MemoryStorage(), transport: t, unmetered: { flag.wifi })
        await engage.screen("Home")
        await engage.frameTaken(shot("00000000ffffffff"), why: .error)
        let recording = await engage.recordingFrames
        XCTAssertFalse(recording)
        let before = t.paths.count
        await engage.frameTaken(shot("ffffffff00000000"), why: .error)
        XCTAssertEqual(t.paths.count, before, "nothing more is sent")
    }

    func testNoFramesWithoutConsentOrWithoutConfig() async throws {
        let t = FakeTransport()
        let plain = try FtEngage(config: EngageConfig(publicKey: "pk_test_ios", endpoint: URL(string: "https://api.example.com")!), storage: MemoryStorage(), transport: t)
        await plain.screen("Home")
        await plain.frameTaken(shot("00000000ffffffff"), why: .error)
        XCTAssertTrue(t.sent.filter { $0.path.hasPrefix("/v1/replay") }.isEmpty)
    }
}
